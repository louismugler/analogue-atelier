import AppKit
import CoreImage
import ImageIO

struct FXMask: Codable, Equatable {
    var shape = 0 // 0: entire image, 1: radial, 2: linear
    var x = 0.5
    var y = 0.5 // From the top, like the position controls.
    var radiusX = 0.3
    var radiusY = 0.3
    var feather = 0.6
    var angle = 0.0
    var inverted = false

    func validate() throws {
        guard (0...2).contains(shape), (0...1).contains(x), (0...1).contains(y),
              (0.02...1).contains(radiusX), (0.02...1).contains(radiusY),
              (0...1).contains(feather), (-180...180).contains(angle) else {
            throw FXError.message("A local mask has invalid settings.")
        }
    }
}

/// The original scan is embedded in presets, so moving the source file cannot break an edit.
struct FXBorderScan: Codable, Equatable {
    var name: String
    var data: Data
    var width: Int
    var height: Int

    static func read(_ url: URL) throws -> FXBorderScan {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 64 * 1024 * 1024 else {
            throw FXError.message("Choose a border scan smaller than 64 MB.")
        }
        let data = try Data(contentsOf: url)
        let dimensions = try inspect(data)
        return FXBorderScan(name: url.lastPathComponent, data: data, width: dimensions.0, height: dimensions.1)
    }

    static func inspect(_ data: Data) throws -> (Int, Int) {
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              ["public.png", "public.tiff", "public.jpeg"].contains(type),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width >= 16, height >= 16, width <= 16384, height <= 16384,
              Double(width) * Double(height) <= 40_000_000 else {
            throw FXError.message("Use a PNG, TIFF or JPEG border scan, up to 40 megapixels and 16,384 pixels per side.")
        }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? (height, width) : (width, height)
    }
}

final class FXFeatureEngine {
    private let skinKernel: CIColorKernel
    private let profileKernel: CIColorKernel
    private let maskKernel: CIColorKernel
    private let overlayKernel: CIColorKernel
    private let clippingKernel: CIColorKernel
    private let cutKernel: CIColorKernel
    private let placementKernel: CIColorKernel
    private var cachedScan: FXBorderScan?
    private var cachedImage: CIImage?

    init() throws {
        func compile(_ source: String) throws -> CIColorKernel {
            guard let kernel = CIColorKernel(source: source) else {
                throw FXError.message("Could not prepare the film and local adjustment renderer.")
            }
            return kernel
        }
        // Smooth opponent-colour qualifier: a colour selection, not face detection.
        // Work in a perceptual-like sqrt encoding while retaining HDR headroom.
        skinKernel = try compile("""
        kernel vec4 skinBias(__sample p, float bias) {
            vec3 c=sqrt(max(p.rgb,vec3(0.0)));
            float l=dot(c,vec3(0.2126,0.7152,0.0722));
            float red=c.r-c.g, yellow=(c.r+c.g)*0.5-c.b;
            float angle=atan(yellow,red+0.000001);
            float hue= smoothstep(0.30,0.72,angle)*(1.0-smoothstep(1.14,1.42,angle));
            float sat=length(vec2(red,yellow))/max(l,0.0001);
            float weight=hue*smoothstep(0.04,0.18,sat)*(1.0-smoothstep(0.9,1.6,sat));
            weight*=smoothstep(0.015,0.08,l);
            if (weight <= 0.0) { return p; }
            float a=bias*weight;
            vec3 chroma=c-vec3(l);
            // Positive: pinker, lighter, gentler saturation. Negative: golden,
            // deeper, more saturated. The tint vector has zero weighted luma.
            vec3 tint=vec3(0.30,-0.119343,0.30)*length(chroma)*a*0.48;
            vec3 changed=(vec3(l)+chroma*(1.0-a*0.24)+tint)*pow(2.0,a*0.10);
            changed=max(changed,vec3(0.0));
            // Retain negative wide-gamut components that are outside the qualifier.
            return vec4(p.rgb+(changed*changed-c*c),p.a);
        }
        """)
        profileKernel = try compile("""
        kernel vec4 printLook(__sample p, vec4 looks, vec3 lights, float blend) {
            vec3 original=p.rgb;
            vec3 c=sqrt(max(original,vec3(0.0)));
            vec3 n=c;
            if (looks.x > 0.5 && looks.x < 2.5) {
                // Original curves and colour crossover; not measured stock emulations.
                float l=dot(c,vec3(0.2126,0.7152,0.0722));
                n=mix(vec3(l),c,1.06);
                n=max(n,vec3(0.0));
                n=pow(n,vec3(0.94));
                n=n/(vec3(1.0)+max(n-0.55,vec3(0.0))*0.28);
                vec3 warmth=looks.x < 1.5 ? vec3(0.020,0.002,-0.013) : vec3(-0.009,0.004,0.018);
                n+=warmth*(0.35+0.65*smoothstep(0.1,0.8,l));
            } else if (looks.x > 2.5) {
                float l=dot(c,vec3(0.26,0.65,0.09));
                n=vec3(pow(max(l,0.0),0.92)/(1.0+max(l-0.6,0.0)*0.25));
            }
            c=mix(c,max(n,vec3(0.0)),looks.y);
            vec3 paper=c;
            if (looks.z > 0.5 && looks.z < 1.5) {
                paper=max((c-0.18)*1.08+0.18,vec3(0.0));
                paper=paper/(vec3(1.0)+max(paper-0.62,vec3(0.0))*0.2);
                paper=paper*vec3(1.014,1.0,0.966)+vec3(0.008,0.006,0.003);
            } else if (looks.z > 1.5 && looks.z < 2.5) {
                paper=max((c-0.18)*1.16+0.18,vec3(0.0))*vec3(0.982,0.997,1.012);
                paper=paper/(vec3(1.0)+max(paper-0.7,vec3(0.0))*0.24);
            } else if (looks.z > 2.5) {
                paper=c*0.88+vec3(0.035,0.034,0.032);
            }
            c=max(mix(c,paper,looks.w),vec3(0.0));
            vec3 result=c*c*pow(vec3(2.0),-lights);
            return vec4(mix(original,result,blend),p.a);
        }
        """)
        let maskWeight = """
            vec2 uv=(destCoord()-photo.xy)/photo.zw;
            uv.y=1.0-uv.y;
            vec2 d=uv-center.xy;
            float weight=1.0;
            if (options.x > 0.5 && options.x < 1.5) {
                float distance=length(d/center.zw);
                weight=1.0-smoothstep(1.0-max(0.001,options.y),1.0,distance);
            } else if (options.x > 1.5) {
                float distance=dot(d,vec2(cos(options.z),sin(options.z)));
                weight=smoothstep(-center.z*0.5,center.z*0.5,distance);
            }
            if (options.x > 0.5 && options.w > 0.5) { weight=1.0-weight; }
        """
        maskKernel = try compile("""
        kernel vec4 localBlend(__sample original, __sample effect, vec4 photo, vec4 center, vec4 options) {
            \(maskWeight)
            return mix(original,effect,weight);
        }
        """)
        overlayKernel = try compile("""
        kernel vec4 maskOverlay(__sample p, vec4 photo, vec4 center, vec4 options) {
            \(maskWeight)
            float inside=step(0.0,uv.x)*step(uv.x,1.0)*step(0.0,uv.y)*step(uv.y,1.0);
            return vec4(mix(p.rgb,vec3(0.75,0.0,0.3),weight*inside*0.45),p.a);
        }
        """)
        clippingKernel = try compile("""
        kernel vec4 clipping(__sample p) {
            // Context works in linear sRGB. These are display-gamut indicators,
            // not evidence of clipping in the wider ProPhoto export or RAW file.
            if (max(p.r,max(p.g,p.b)) >= 1.0) { return vec4(1.0,0.0,0.0,p.a); }
            if (min(p.r,min(p.g,p.b)) <= 0.0) { return vec4(0.0,0.06,1.0,p.a); }
            return p;
        }
        """)
        cutKernel = try compile("""
        kernel vec4 cutOpening(__sample p, vec4 opening) {
            vec2 q=destCoord();
            float inside=step(opening.x,q.x)*step(q.x,opening.x+opening.z)*step(opening.y,q.y)*step(q.y,opening.y+opening.w);
            return p*(1.0-inside);
        }
        """)
        placementKernel = try compile("""
        kernel vec4 placePhoto(__sample photo, __sample backing, vec4 rect) {
            vec2 p=destCoord();
            bool inside=p.x>=rect.x && p.y>=rect.y && p.x<rect.x+rect.z && p.y<rect.y+rect.w;
            return inside ? photo : backing;
        }
        """)
    }

    func skin(_ image: CIImage, settings s: FXSettings) throws -> CIImage {
        guard s.skinBias != 0, s.filmBlend > 0 else { return image }
        guard let result=skinKernel.apply(extent:image.extent,arguments:[image,s.skinBias*s.filmBlend]) else {
            throw FXError.message("Skin Bias rendering failed.")
        }
        return result
    }

    func color(_ image: CIImage, settings s: FXSettings) throws -> CIImage {
        guard s.filmBlend > 0, s.negativeLook != 0 || s.paperLook != 0 || s.printerCyan != 0 || s.printerMagenta != 0 || s.printerYellow != 0 else { return image }
        guard let result=profileKernel.apply(extent:image.extent,arguments:[image,
            CIVector(x:Double(s.negativeLook),y:s.negativeAmount,z:Double(s.paperLook),w:s.paperAmount),
            CIVector(x:s.printerCyan,y:s.printerMagenta,z:s.printerYellow),s.filmBlend]) else {
            throw FXError.message("Negative and print rendering failed.")
        }
        return result
    }

    private func maskArguments(_ mask: FXMask, photo: CGRect) -> [Any] {
        [CIVector(x:photo.minX,y:photo.minY,z:photo.width,w:photo.height),
         CIVector(x:mask.x,y:mask.y,z:mask.radiusX,w:mask.radiusY),
         CIVector(x:Double(mask.shape),y:mask.feather,z:mask.angle * .pi/180,w:mask.inverted ? 1:0)]
    }

    func blend(_ original: CIImage, _ effect: CIImage, mask: FXMask) throws -> CIImage {
        guard mask.shape != 0 else { return effect }
        guard let result=maskKernel.apply(extent:original.extent,arguments:[original,effect]+maskArguments(mask,photo:original.extent)) else {
            throw FXError.message("Local mask rendering failed.")
        }
        return result
    }

    func preview(_ image: CIImage, clipping: Bool, mask: FXMask?, photo: CGRect) throws -> CIImage {
        var result=image
        if clipping {
            guard let next=clippingKernel.apply(extent:result.extent,arguments:[result]) else { throw FXError.message("Clipping preview failed.") }
            result=next
        }
        if let mask, mask.shape != 0 {
            guard let next=overlayKernel.apply(extent:result.extent,arguments:[result]+maskArguments(mask,photo:photo)) else { throw FXError.message("Mask preview failed.") }
            result=next
        }
        return result
    }

    func scanImage(_ scan: FXBorderScan) throws -> CIImage {
        if cachedScan == scan, let cachedImage { return cachedImage }
        let size=try FXBorderScan.inspect(scan.data)
        guard size.0==scan.width, size.1==scan.height,
              let image=CIImage(data:scan.data,options:[.applyOrientationProperty:true]) else {
            throw FXError.message("The saved border scan is damaged or has inconsistent dimensions.")
        }
        let normalized=image.transformed(by:CGAffineTransform(translationX:-image.extent.minX,y:-image.extent.minY))
        cachedScan=scan; cachedImage=normalized
        return normalized
    }

    /// Detect the central transparent opening, excluding transparency around a scan's outside.
    func opening(_ scan: FXBorderScan, engine: FXEngine) throws -> (Double,Double,Double,Double)? {
        let image=engine.previewSource(try scanImage(scan),edge:384)
        let w=Int(image.extent.width),h=Int(image.extent.height)
        guard w>2,h>2 else { return nil }
        var rgba=[UInt8](repeating:0,count:w*h*4)
        rgba.withUnsafeMutableBytes { engine.context.render(image,toBitmap:$0.baseAddress!,rowBytes:w*4,
            bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:engine.displaySpace) }
        let center=(h/2)*w+w/2
        guard rgba[center*4+3]<16 else { return nil }
        var seen=[Bool](repeating:false,count:w*h),todo=[center],i=0
        seen[center]=true
        var left=w,right=0,firstRow=h,lastRow=0
        while i<todo.count {
            let index=todo[i]; i+=1
            let x=index%w,y=index/w
            left=min(left,x);right=max(right,x);firstRow=min(firstRow,y);lastRow=max(lastRow,y)
            if x==0 || x==w-1 || y==0 || y==h-1 { return nil }
            for n in [index-1,index+1,index-w,index+w] where !seen[n] && rgba[n*4+3]<16 {
                seen[n]=true;todo.append(n)
            }
        }
        // Bitmap output is stored top-row first, despite Core Image's bottom-left coordinates.
        let values=(Double(left)/Double(w),1-Double(right+1)/Double(w),Double(firstRow)/Double(h),1-Double(lastRow+1)/Double(h))
        guard [values.0,values.1,values.2,values.3].allSatisfy({(0...0.45).contains($0)}) else { return nil }
        return values
    }

    static func scanLayout(bounds: CGRect, settings s: FXSettings) -> (canvas:CGRect,photo:CGRect) {
        guard let scan=s.borderScan else { return (bounds,bounds) }
        let w=Double(s.scanRotation%2==0 ? scan.width:scan.height)
        let h=Double(s.scanRotation%2==0 ? scan.height:scan.width)
        let scale=max(bounds.width/(w*(1-s.scanLeft-s.scanRight)),bounds.height/(h*(1-s.scanTop-s.scanBottom)))
        let width=ceil(w*scale),height=ceil(h*scale)
        let x=(w*scale*s.scanLeft+(w*scale*(1-s.scanLeft-s.scanRight)-bounds.width)/2).rounded()
        let y=(h*scale*s.scanBottom+(h*scale*(1-s.scanTop-s.scanBottom)-bounds.height)/2).rounded()
        return (CGRect(x:0,y:0,width:width,height:height),CGRect(x:x,y:y,width:bounds.width,height:bounds.height))
    }

    // Custom optical kernels can have defined pixels beyond their cropped
    // extent. Explicitly select the backing there before adding any frame.
    func placePhoto(_ image:CIImage,photo:CGRect,canvas:CGRect,backing:CIImage) throws -> CIImage {
        let placed=image.transformed(by:CGAffineTransform(translationX:photo.minX-image.extent.minX,
                                                          y:photo.minY-image.extent.minY)).composited(over:backing)
        guard let result=placementKernel.apply(extent:canvas,arguments:[placed,backing,
            CIVector(x:photo.minX,y:photo.minY,z:photo.width,w:photo.height)]) else {
            throw FXError.message("Could not place the photo inside its frame.")
        }
        return result
    }

    func frame(_ image: CIImage, settings s: FXSettings) throws -> CIImage {
        guard let scan=s.borderScan else { throw FXError.message("Import a border scan first.") }
        let layout=Self.scanLayout(bounds:image.extent,settings:s)
        guard layout.canvas.width<=32768, layout.canvas.height<=32768,
              layout.canvas.width*layout.canvas.height<=150_000_000 else {
            throw FXError.message("This scan opening would create a canvas larger than 150 megapixels. Reduce the opening insets or use a scan closer to your photo’s aspect ratio.")
        }
        var border=try scanImage(scan)
        let orientations: [CGImagePropertyOrientation] = [.up,.right,.down,.left]
        border=border.oriented(orientations[s.scanRotation])
        border=border.transformed(by:CGAffineTransform(translationX:-border.extent.minX,y:-border.extent.minY))
        if !s.scanUsesAlpha {
            let w=border.extent.width,h=border.extent.height
            guard let cut=cutKernel.apply(extent:border.extent,arguments:[border,CIVector(x:w*s.scanLeft,y:h*s.scanBottom,
                z:w*(1-s.scanLeft-s.scanRight),w:h*(1-s.scanTop-s.scanBottom))]) else { throw FXError.message("Could not cut the scan opening.") }
            border=cut
        }
        let scale=max(image.extent.width/(border.extent.width*(1-s.scanLeft-s.scanRight)),
                      image.extent.height/(border.extent.height*(1-s.scanTop-s.scanBottom)))
        border=border.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        let backing=CIImage(color:FXEngine.frameColor(s)).cropped(to:layout.canvas)
        let photo=try placePhoto(image,photo:layout.photo,canvas:layout.canvas,backing:backing)
        return border.composited(over:photo).cropped(to:layout.canvas)
    }
}
