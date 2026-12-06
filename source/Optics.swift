import AppKit
import CoreImage
import CryptoKit

struct FXOpticsSettings: Codable, Equatable {
    var mode = 0 // Off, soft focus, radial spin, radial zoom, aperture bokeh, vintage swirl.
    var amount = 0.0
    var radius = 0.018 // Fraction of the short image side.
    var x = 0.5
    var y = 0.5
    var focus = 0.22
    var feather = 0.55
    var shape = 0 // Round, six blades, eight blades, oval, ring.
    var rotation = 0.0
    var anamorphic = 1.0
    var swirl = 0.0
    var highlights = 0.0
    var aberration = 0.0
    func validate() throws {
        guard (0...5).contains(mode), (0...1).contains(amount), (0.001...0.045).contains(radius),
              (0...1).contains(x), (0...1).contains(y), (0...1).contains(focus),
              (0.02...1).contains(feather), (0...4).contains(shape), (-180...180).contains(rotation),
              (0.5...2.5).contains(anamorphic), (0...1).contains(swirl),
              (0...1).contains(highlights), (-1...1).contains(aberration) else {
            throw FXError.message("The lens settings are invalid.")
        }
    }
}

struct FXWearSettings: Codable, Equatable {
    var amount = 0.0
    var dust = 0.3
    var size = 1.0
    var scratches = 0.15
    var width = 1.0
    var length = 0.35
    var angle = 0.0
    var distribution = 0 // Uniform, edges, clusters.
    var tone = 0 // Dark, light, mixed.
    var seed = 42
    var perImage = false
    func validate() throws {
        guard (0...1).contains(amount), (0...1).contains(dust), (0.3...4).contains(size),
              (0...1).contains(scratches), (0.3...4).contains(width), (0.02...1).contains(length),
              (-90...90).contains(angle), (0...2).contains(distribution), (0...2).contains(tone),
              (0...999999).contains(seed) else { throw FXError.message("The dust and scratch settings are invalid.") }
    }
}

struct FXLinkedLightSettings: Codable, Equatable {
    var enabled = false
    var x = 0.76
    var y = 0.24
    var search = 0.06
    var threshold = 0.35
    var gain = 0.65
    var offsetX = 0.0
    var offsetY = 0.0
    var direction = 0.0
    func validate() throws {
        guard (0...1).contains(x), (0...1).contains(y), (0.005...0.2).contains(search),
              (0...0.95).contains(threshold), (0...2).contains(gain),
              (-0.25...0.25).contains(offsetX), (-0.25...0.25).contains(offsetY),
              (-180...180).contains(direction) else { throw FXError.message("The light-source settings are invalid.") }
    }
}

/// Platform-stable, seeded randomness. No wall clock, file metadata or Swift Hasher.
struct FXPatternRandom {
    var state: UInt64
    mutating func unit() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z=state
        z=(z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z=(z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11)/9007199254740992.0
    }
    static func seed(_ settings:FXWearSettings, identity:String) -> UInt64 {
        guard settings.perImage else { return UInt64(settings.seed) }
        let digest=SHA256.hash(data:Data(("Dunkelkammer wear v1|"+String(settings.seed)+"|"+identity).utf8))
        return digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
}

final class FXOpticalEngine {
    private let blurKernel: CIKernel
    private let ellipticalBlurKernel: CIKernel
    private let aberrationKernel: CIKernel
    private let wearKernel: CIColorKernel
    private var cachedWearKey: String?
    private var cachedWearImage: CIImage?

    init() throws {
        // Fixed low-discrepancy aperture integration. The small prefilter fills
        // sampling gaps in bright point lights without quantizing image colour.
        let blurSource="""
        kernel vec4 lens(sampler image, sampler softened, vec4 geometry, vec4 blur,
                         vec4 aperture, vec4 style) {
            vec2 p=destCoord(), center=geometry.xy;
            float unit=geometry.z;
            vec2 d=(p-center)/unit;
            float distance=length(d);
            float weight=blur.y < 0.0001 ? 1.0 : smoothstep(blur.y,blur.y+blur.z*0.65,distance);
            vec4 original=sample(image,samplerTransform(image,p));
            if (weight < 0.00001 || blur.w <= 0.0) { return original; }
            if (style.x < 1.5) {
                return vec4(mix(original.rgb,sample(softened,samplerTransform(softened,p)).rgb,weight*blur.w),original.a);
            }
            vec3 sum=vec3(0.0); float total=0.0;
            float theta=atan(d.y,d.x);
            for (int i=0;i<192;i++) {
                float t=(float(i)+0.5)/192.0;
                vec2 pos=p;
                if (style.x > 1.5 && style.x < 2.5) {
                    float angle=(t-0.5)*blur.x/unit*14.0;
                    vec2 v=p-center;
                    pos=center+vec2(v.x*cos(angle)-v.y*sin(angle),v.x*sin(angle)+v.y*cos(angle));
                } else if (style.x > 2.5 && style.x < 3.5) {
                    pos=center+(p-center)*(1.0+(t-0.5)*blur.x/unit*9.0);
                } else {
                    float a=float(i)*2.39996323;
                    float r=sqrt(t);
                    if (aperture.x > 3.5) { r=sqrt(0.48+t*0.52); }
                    float sides=aperture.x < 1.5 ? 6.0:8.0;
                    if (aperture.x > 0.5 && aperture.x < 2.5) {
                        float sector=6.2831853/sides;
                        r*=cos(3.14159265/sides)/cos(mod(a+3.14159265/sides,sector)-3.14159265/sides);
                    }
                    vec2 offset=vec2(cos(a),sin(a))*r;
                    float oval=aperture.x > 2.5 && aperture.x < 3.5 ? 1.8:1.0;
                    offset.x/=sqrt(aperture.z*oval);offset.y*=sqrt(aperture.z*oval);
                    float turn=aperture.y;
                    vec2 normal=vec2(cos(theta),sin(theta));
                    float stretch=1.0+aperture.w*min(distance,1.0)*2.5;
                    if (aperture.w > 0.0) {
                        // Tangential elongation creates a controllable swirly field.
                        offset=normal*offset.x/sqrt(stretch)+vec2(-normal.y,normal.x)*offset.y*sqrt(stretch);
                    }
                    offset=vec2(offset.x*cos(turn)-offset.y*sin(turn),offset.x*sin(turn)+offset.y*cos(turn));
                    pos=p+offset*blur.x;
                }
                vec4 c=sample(softened,samplerTransform(softened,pos));
                float l=max(0.0,dot(c.rgb,vec3(0.2126,0.7152,0.0722)));
                float w=1.0+style.y*smoothstep(0.25,1.0,l)*3.0;
                sum+=c.rgb*w; total+=w;
            }
            return vec4(mix(original.rgb,sum/max(total,0.0001),weight*blur.w),original.a);
        }
        """
        let ellipseSource=blurSource.replacingOccurrences(of:"smoothstep(blur.y,blur.y+blur.z*0.65,distance)",
            with:"smoothstep(blur.y,blur.y+blur.z*0.65,length(d*vec2(sqrt(geometry.w),1.0/sqrt(geometry.w))))")
        guard let blur=CIKernel(source:blurSource), let ellipse=CIKernel(source:ellipseSource), let aberration=CIKernel(source:"""
        kernel vec4 fringe(sampler image, vec4 geometry, float amount) {
            vec2 p=destCoord(),d=(p-geometry.xy)/geometry.z;
            float radius=length(d);
            vec2 shift=d*radius*amount*geometry.z*0.003;
            vec4 c=sample(image,samplerTransform(image,p));
            float r=sample(image,samplerTransform(image,p+shift)).r;
            float b=sample(image,samplerTransform(image,p-shift)).b;
            return vec4(r,c.g,b,c.a);
        }
        """), let wear=CIColorKernel(source:"""
        kernel vec4 wear(__sample image, __sample mask, float amount) {
            vec3 dark=image.rgb*(1.0-mask.r*amount*0.95);
            vec3 result=dark+(vec3(1.0)-min(dark,vec3(1.0)))*mask.g*amount*0.8;
            return vec4(result,image.a);
        }
        """) else { throw FXError.message("Could not prepare lens, dust and scratch effects.") }
        blurKernel=blur;ellipticalBlurKernel=ellipse;aberrationKernel=aberration;wearKernel=wear
    }

    func lens(_ image:CIImage, settings s:FXOpticsSettings, focusAspect:Double=1) throws -> CIImage {
        let bounds=image.extent, unit=min(bounds.width,bounds.height)
        let geometry=CIVector(x:bounds.minX+bounds.width*s.x,y:bounds.minY+bounds.height*(1-s.y),z:unit,w:focusAspect)
        let kernel=focusAspect==1 ? blurKernel:ellipticalBlurKernel
        var result=image
        if s.mode != 0 && s.amount > 0 {
            let radius=unit*s.radius
            if s.mode == 1 {
                let soft=image.clampedToExtent().applyingGaussianBlur(sigma:radius*0.45).cropped(to:bounds)
                // Reuse the aperture integration at effectively zero radius for
                // a smooth, spatially feathered mix of the Gaussian stage.
                guard let output=kernel.apply(extent:bounds,roiCallback:{ _,_ in bounds },arguments:[image,soft.clampedToExtent(),geometry,
                    CIVector(x:0,y:s.focus,z:s.feather,w:s.amount),CIVector(x:0,y:0,z:1,w:0),CIVector(x:1,y:0,z:0,w:0)]) else { throw FXError.message("Soft focus failed.") }
                result=output
            } else {
                let sigma=s.mode==4 ? max(0.25,radius/12.0):0.25
                let prefilter=image.clampedToExtent().applyingGaussianBlur(sigma:sigma).cropped(to:bounds).clampedToExtent()
                guard let output=kernel.apply(extent:bounds,roiCallback:{ _,_ in bounds },arguments:[image,prefilter,geometry,
                    CIVector(x:radius,y:s.focus,z:s.feather,w:s.amount),
                    CIVector(x:Double(s.shape),y:s.rotation * .pi/180,z:s.anamorphic,w:s.swirl),
                    CIVector(x:Double(s.mode),y:s.mode==4 ? s.highlights:0,z:0,w:0)]) else { throw FXError.message("Lens blur failed.") }
                result=output
            }
        }
        if s.aberration != 0 {
            guard let output=aberrationKernel.apply(extent:bounds,roiCallback:{ _,_ in bounds },arguments:[result.clampedToExtent(),geometry,s.aberration]) else { throw FXError.message("Lens colour fringe failed.") }
            result=output
        }
        return result.cropped(to:bounds)
    }

    func resolveLight(_ image:CIImage, settings raw:FXSettings, engine:FXEngine) throws -> FXSettings {
        var s=raw;let light=s.linkedLight
        guard light.enabled else { return s }
        // Always sample the same analysis size, independent of Fit/100% rendering.
        let scale=min(1,384/max(image.extent.width,image.extent.height))
        let resized=image.clampedToExtent().applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:scale,kCIInputAspectRatioKey:1])
        let w=max(1,Int(image.extent.width*scale)),h=max(1,Int(image.extent.height*scale))
        let rect=CGRect(x:0,y:0,width:w,height:h)
        var data=[Float](repeating:0,count:w*h*4)
        engine.context.render(resized,toBitmap:&data,rowBytes:w*16,bounds:rect,format:.RGBAf,colorSpace:engine.workingSpace)
        // Bitmap rows are top-down, matching the editor coordinates.
        let cx=light.x*Double(w),cy=light.y*Double(h),r=max(2,light.search*Double(min(w,h)))
        var weight=0.0,px=0.0,py=0.0,luminance=0.0
        for y in max(0,Int(cy-r))...min(h-1,Int(cy+r)) { for x in max(0,Int(cx-r))...min(w-1,Int(cx+r)) {
            let distance=hypot((Double(x)+0.5-cx)/r,(Double(y)+0.5-cy)/r)
            if distance>1 { continue }
            let i=(y*w+x)*4,l=max(0,Double(data[i])*0.2126+Double(data[i+1])*0.7152+Double(data[i+2])*0.0722)
            let excess=max(0,l-light.threshold),v=excess*excess*(1-distance*0.5)
            weight+=v;px+=(Double(x)+0.5)*v;py+=(Double(y)+0.5)*v;luminance+=l*v
        }}
        let x=weight>0.00001 ? px/weight/Double(w):light.x
        let y=weight>0.00001 ? py/weight/Double(h):light.y
        s.x=max(0,min(1,x+light.offsetX));s.y=max(0,min(1,y+light.offsetY))
        let direction = -atan2((s.y-0.5)*Double(h),(0.5-s.x)*Double(w))*180/Double.pi+light.direction
        s.rotation=(direction+540).truncatingRemainder(dividingBy:360)-180
        s.intensity=weight>0.00001 ? min(2,light.gain*sqrt(max(0,luminance/weight))*1.3):0
        return s
    }

    func wear(_ image:CIImage, settings s:FXWearSettings, identity:String) throws -> CIImage {
        guard s.amount>0, s.dust>0 || s.scratches>0 else { return image }
        let bounds=image.extent,w=Int(bounds.width.rounded(.up)),h=Int(bounds.height.rounded(.up))
        let seed=FXPatternRandom.seed(s,identity:identity)
        // Amount is composited independently and does not require a new mask.
        var pattern=s;pattern.amount=0
        let key=String(w)+"x"+String(h)+":"+String(seed)+":"+(try JSONEncoder().encode(pattern)).base64EncodedString()
        let mask:CIImage
        if key==cachedWearKey,let cached=cachedWearImage { mask=cached }
        else {
            guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw FXError.message("Could not prepare the dust mask.") }
            ctx.setFillColor(CGColor(red:0,green:0,blue:0,alpha:1));ctx.fill(CGRect(x:0,y:0,width:w,height:h))
            ctx.setShouldAntialias(true);ctx.setLineCap(.round)
            let unit=Double(min(w,h));var random=FXPatternRandom(state:seed)
            // Resolve all positions in normalized photo coordinates before rasterization.
            let clusters=(0..<5).map { _ in CGPoint(x:random.unit(),y:random.unit()) }
            func position(_ random:inout FXPatternRandom)->CGPoint {
                var x=random.unit(),y=random.unit()
                if s.distribution==1 {
                    let edge=Int(random.unit()*4),inset=pow(random.unit(),2)*0.18
                    if edge==0 {x=inset};if edge==1 {x=1-inset};if edge==2 {y=inset};if edge==3 {y=1-inset}
                } else if s.distribution==2 {
                    let center=clusters[min(4,Int(random.unit()*5))]
                    x=max(0,min(1,center.x+(x-0.5)*0.22));y=max(0,min(1,center.y+(y-0.5)*0.22))
                }
                return CGPoint(x:x*Double(w),y:y*Double(h))
            }
            func color(_ random:inout FXPatternRandom)->CGColor {
                let light=s.tone==1 || (s.tone==2 && random.unit()>0.5),value=0.4+random.unit()*0.6
                return CGColor(red:light ? 0:value,green:light ? value:0,blue:0,alpha:1)
            }
            for _ in 0..<Int((s.dust*420).rounded()) {
                let p=position(&random),size=unit*0.0015*s.size*(0.25+pow(random.unit(),2)*1.9)
                let stretch=0.45+random.unit()*0.65,turn=random.unit()*Double.pi
                ctx.saveGState();ctx.translateBy(x:p.x,y:p.y);ctx.rotate(by:turn)
                ctx.setFillColor(color(&random))
                let path=CGMutablePath()
                for j in 0..<9 {
                    let angle=Double(j)*2*Double.pi/9,r=size*(0.55+random.unit()*0.45)
                    let point=CGPoint(x:cos(angle)*r,y:sin(angle)*r*stretch)
                    if j==0 {path.move(to:point)} else {path.addLine(to:point)}
                }
                path.closeSubpath();ctx.addPath(path);ctx.fillPath();ctx.restoreGState()
            }
            for _ in 0..<Int((s.scratches*38).rounded()) {
                let p=position(&random),length=unit*s.length*(0.25+random.unit()*0.75)
                let angle=s.angle * .pi/180+(random.unit()-0.5)*0.10
                let dx=sin(angle)*length,dy=cos(angle)*length,curve=(random.unit()-0.5)*unit*0.012
                let path=CGMutablePath();path.move(to:CGPoint(x:p.x-dx/2,y:p.y-dy/2))
                path.addCurve(to:CGPoint(x:p.x+dx/2,y:p.y+dy/2),control1:CGPoint(x:p.x-dx/6+curve,y:p.y-dy/6),control2:CGPoint(x:p.x+dx/6-curve,y:p.y+dy/6))
                ctx.setStrokeColor(color(&random));ctx.setLineWidth(unit*0.00035*s.width*(0.5+random.unit()))
                ctx.addPath(path);ctx.strokePath()
            }
            guard let cg=ctx.makeImage() else { throw FXError.message("Could not finish the dust mask.") }
            mask=CIImage(cgImage:cg,options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(translationX:bounds.minX,y:bounds.minY))
            cachedWearKey=key;cachedWearImage=mask
        }
        guard let result=wearKernel.apply(extent:bounds,arguments:[image,mask,s.amount]) else { throw FXError.message("Dust compositing failed.") }
        return result
    }
}
