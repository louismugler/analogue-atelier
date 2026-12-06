import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct RenderRequest: Decodable {
    let input: String
    let output: String
    let original: String
    let settings: FXSettings
    let preview: Bool
}

func writeJPEG(_ engine: FXEngine, _ image: CIImage, to url: URL, width: Int = 720, height: Int = 500) throws {
    let box = CGRect(x:0,y:0,width:width,height:height)
    let scale = min(CGFloat(width)/image.extent.width,CGFloat(height)/image.extent.height)
    var fit = image.applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:scale,kCIInputAspectRatioKey:1])
    fit = fit.transformed(by:CGAffineTransform(translationX:(CGFloat(width)-fit.extent.width)/2-fit.extent.minX,
                                              y:(CGFloat(height)-fit.extent.height)/2-fit.extent.minY))
    let background = CIImage(color:CIColor(red:0.055,green:0.055,blue:0.06)).cropped(to:box)
    let result = fit.composited(over:background).cropped(to:box)
    guard let cg = engine.context.createCGImage(result,from:box,format:.RGBA8,colorSpace:engine.displaySpace),
          let dst = CGImageDestinationCreateWithURL(url as CFURL,UTType.jpeg.identifier as CFString,1,nil)
    else { throw FXError.message("Could not create the preview.") }
    CGImageDestinationAddImage(dst,cg,[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else { throw FXError.message("Could not save the preview.") }
}

func smallSource(_ engine: FXEngine, url: URL) throws -> CIImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:1440] as CFDictionary) else { return engine.previewSource(try engine.load(url)) }
    return CIImage(cgImage:cg)
}

func pixelData(_ engine: FXEngine, _ image: CIImage) -> [Float] {
    let bounds = image.extent.integral
    var pixels = [Float](repeating:0,count:Int(bounds.width*bounds.height)*4)
    pixels.withUnsafeMutableBytes { bytes in
        engine.context.render(image,toBitmap:bytes.baseAddress!,rowBytes:Int(bounds.width)*16,bounds:bounds,
                              format:.RGBAf,colorSpace:engine.workingSpace)
    }
    return pixels
}

func selfTest(_ root: URL) throws {
    let engine = try FXEngine()
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let full = FXEngine.demo(), small = engine.previewSource(full,edge:360)
    let neutral = FXSettings()
    var combo = neutral
    for stage in 0...6 {
        if stage==1 { combo.shadowAmount=0.3; combo.highlightAmount=0.2 }
        if stage==2 { combo.halation=0.4 }
        if stage==3 { combo.bloom=0.18 }
        if stage==4 { combo.intensity=0.65 }
        if stage==5 { combo.grain=0.35 }
        if stage==6 { combo.frameStyle=1 }
        let result=try engine.render(full,settings:combo)
        let probe=pixelData(engine,result)
        guard stride(from:3,to:probe.count,by:4).allSatisfy({abs(probe[$0]-1)<0.01}) else {
            throw FXError.message("Effect stacking corrupted opacity at stage \(stage).")
        }
        print("Combination stage \(stage): max=\(probe.max() ?? -1), mean=\(probe.reduce(0,+)/Float(probe.count))")
        try writeJPEG(engine,result,to:root.appendingPathComponent("stage-\(stage).jpg"))
    }
    let before = pixelData(engine,small)
    let after = pixelData(engine,try engine.render(small,settings:neutral))
    print("Renderer diagnostic: source range \(before.min() ?? -1)...\(before.max() ?? -1), extent \(small.extent)")
    guard before.contains(where:{$0 > 0.01}) else { throw FXError.message("The graphics service returned an empty image. Run with access to macOS graphics services.") }
    guard before == after else { throw FXError.message("Neutral settings changed the image.") }
    print("PASS: neutral settings are pixel-identical")
    var variants: [(String,FXSettings)] = []
    for i in 0...4 { variants.append(("flare-\(i)",FXSettings.preset(i))) }
    var s = neutral; s.shadowAmount=0.7; s.highlightAmount=0.6; variants.append(("split-tone",s))
    s=neutral; s.contrast=1.2; s.rolloff=0.5; s.density=0.4; variants.append(("film-color",s))
    s=neutral; s.bloom=0.8; variants.append(("bloom",s))
    s=neutral; s.halation=0.9; s.halationRadius=0.02; variants.append(("halation",s))
    s=neutral; s.grain=0.8; variants.append(("grain",s))
    s=neutral; s.vignette=0.7; variants.append(("vignette",s))
    for (name,setting) in variants {
        let rendered = try engine.render(small,settings:setting)
        let pixels = pixelData(engine,rendered)
        guard pixels.allSatisfy({$0.isFinite}), zip(before,pixels).contains(where:{abs($0-$1)>0.0001}) else {
            throw FXError.message("\(name) did not produce a valid visible change.")
        }
        try writeJPEG(engine,try engine.render(full,settings:setting),to:root.appendingPathComponent(name+".jpg"))
        print("PASS: \(name) changes pixels without invalid values")
    }
    s=neutral; s.grain=0.7
    guard pixelData(engine,try engine.render(small,settings:s)) == pixelData(engine,try engine.render(small,settings:s)) else {
        throw FXError.message("Grain is not deterministic.")
    }
    print("PASS: grain is deterministic")
    for style in 1...2 {
        for aspect in 0...5 {
            s=neutral; s.frameStyle=style; s.frameAspect=aspect
            let result = try engine.render(small,settings:s)
            guard result.extent.width>=small.extent.width, result.extent.height>=small.extent.height else {
                throw FXError.message("Frame cropped the source.")
            }
        }
    }
    s=neutral; s.frameStyle=2; s.frameAspect=2; s.frameColor=2
    try writeJPEG(engine,try engine.render(full,settings:s),to:root.appendingPathComponent("frame.jpg"))
    print("PASS: all frame modes expand the canvas")
    var invalid = neutral; invalid.grain = .nan
    do { _ = try invalid.validated(); throw FXError.message("Accepted NaN") } catch FXError.message(let m) where m != "Accepted NaN" {}
    print("PASS: invalid settings rejected")
    let src = root.appendingPathComponent("source.tif"), dst = root.appendingPathComponent("result.tif")
    guard let cg = engine.context.createCGImage(small,from:small.extent,format:.RGBA16,colorSpace:CGColorSpace(name:CGColorSpace.displayP3)!),
          let dest = CGImageDestinationCreateWithURL(src as CFURL,UTType.tiff.identifier as CFString,1,nil) else { throw FXError.message("Fixture failed.") }
    CGImageDestinationAddImage(dest,cg,[kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFCopyright:"Dunkelkammer test"],
                                      kCGImagePropertyExifDictionary:[kCGImagePropertyExifDateTimeOriginal:"2026:09:30 12:00:00"]] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw FXError.message("Fixture write failed.") }
    let sourceBytes = try Data(contentsOf:src)
    s=FXSettings.preset(0); s.shadowAmount=0.3; s.highlightAmount=0.2; s.halation=0.4; s.grain=0.35; s.frameStyle=1
    try engine.save(try engine.load(src),input:src,output:dst,settings:s,original:src.path)
    let outputSource = CGImageSourceCreateWithURL(dst as CFURL,nil)!
    let out = CGImageSourceCreateImageAtIndex(outputSource,0,nil)!
    let properties = CGImageSourceCopyPropertiesAtIndex(outputSource,0,nil)! as NSDictionary
    let tiff = properties[kCGImagePropertyTIFFDictionary] as? NSDictionary
    guard out.bitsPerComponent==16, out.colorSpace?.name==cg.colorSpace?.name,
          tiff?[kCGImagePropertyTIFFCopyright] as? String == "Dunkelkammer test",
          try Data(contentsOf:src)==sourceBytes else { throw FXError.message("TIFF depth, profile, metadata or source-preservation check failed.") }
    let savedBytes = try Data(contentsOf:dst)
    do { try engine.save(small,input:src,output:dst,settings:s,original:src.path); throw FXError.message("Overwrote existing file") }
    catch FXError.message(let m) where m != "Overwrote existing file" {}
    guard try Data(contentsOf:dst)==savedBytes else { throw FXError.message("Collision damaged output.") }
    let recipe = try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:dst.path+".dunkelkammer.json")))
    guard recipe.settings==s else { throw FXError.message("Recipe round trip failed.") }
    print("PASS: 16-bit TIFF, Display P3 profile, copyright, source preservation, collision protection, settings round trip")
    try writeJPEG(engine,try engine.render(full,settings:s),to:root.appendingPathComponent("combined.jpg"))
    // Density: greys invariant, signed/monotonic response, hue ratios preserved,
    // and highlight depth has a measurable effect on bright saturated patches.
    func patch(_ rgb: [CGFloat]) -> CIImage {
        CIImage(color:CIColor(red:rgb[0],green:rgb[1],blue:rgb[2])).cropped(to:CGRect(x:0,y:0,width:32,height:32))
    }
    func firstPixel(_ image: CIImage, _ setting: FXSettings) throws -> [Float] {
        Array(pixelData(engine,try engine.render(image,settings:setting)).prefix(3))
    }
    func luma(_ p: [Float]) -> Float { p[0]*0.2126+p[1]*0.7152+p[2]*0.0722 }
    for grey: CGFloat in [0,0.02,0.18,0.5,0.95,1] {
        let image=patch([grey,grey,grey]), baseline=try firstPixel(image,neutral)
        for d in [-1.0,0.25,1.0] {
            s=neutral; s.densityModel=1; s.density=d
            let changed=try firstPixel(image,s)
            guard zip(baseline,changed).allSatisfy({abs($0-$1)<0.000002}) else { throw FXError.message("Density tinted or darkened a neutral patch.") }
        }
    }
    for rgb: [CGFloat] in [[0.9,0.2,0.08],[0.1,0.7,0.2],[0.15,0.25,0.9],[0.9,0.8,0.1]] {
        let image=patch(rgb), baseline=try firstPixel(image,neutral)
        var previous=luma(baseline)
        for d in [0.25,0.5,1.0] {
            s=neutral; s.densityModel=1; s.density=d
            let changed=try firstPixel(image,s)
            guard luma(changed)<previous, abs(changed[0]/changed[1]-baseline[0]/baseline[1])<0.002 else {
                throw FXError.message("Density did not deepen colour monotonically or changed hue.")
            }
            previous=luma(changed)
        }
        s.density = -1
        guard luma(try firstPixel(image,s))>luma(baseline) else { throw FXError.message("Negative density did not lighten colour.") }
    }
    s=neutral; s.densityModel=1; s.density=1; s.densityDepth=0
    let bright=patch([0.9,0.85,0.1]), protected=try firstPixel(bright,s)
    s.densityDepth=1
    guard luma(try firstPixel(bright,s))<luma(protected) else { throw FXError.message("Highlight depth is inactive.") }
    print("PASS: legacy signed density, neutral protection, monotonic colour luminance, hue preservation, highlight depth")

    let black=CIImage(color:.black).cropped(to:CGRect(x:0,y:0,width:400,height:300))
    let highlight=CIImage(color:.white).cropped(to:CGRect(x:170,y:100,width:60,height:100)).composited(over:black)
    s=neutral; s.halation=1; s.halationRadius=0.008; s.halationHue=0; s.halationDiffusion=0
    let tight=pixelData(engine,try engine.render(highlight,settings:s))
    s.halationDiffusion=1
    let diffuse=pixelData(engine,try engine.render(highlight,settings:s))
    let near=(150*400+167)*4, far=(150*400+155)*4, flat=(150*400+20)*4
    guard tight[near]>tight[near+1]*5, diffuse[far]>tight[far]+0.0001, diffuse[flat]<0.00001 else {
        throw FXError.message("Halation colour, diffusion or highlight selection failed.")
    }
    try writeJPEG(engine,try engine.render(highlight,settings:s),to:root.appendingPathComponent("halation-edge-check.jpg"))
    print("PASS: halation follows bright edges; red hue and wider diffusion respond independently")

    for style in 0...6 {
        for orientation in 0...2 {
            let portrait=full.transformed(by:CGAffineTransform(rotationAngle:.pi/2))
                .transformed(by:CGAffineTransform(translationX:1000,y:0))
            for (label,source) in [("landscape",full),("portrait",portrait)] {
                s=neutral; s.frameStyle=style; s.frameColor=style>=3 ? 0 : 2
                s.frameWidth=0.08; s.frameCorner=0.008; s.frameWear=0.3; s.frameOrientation=orientation
                let framed=try engine.render(source,settings:s)
                guard framed.extent.width>=source.extent.width,framed.extent.height>=source.extent.height else {
                    throw FXError.message("Frame reduced the photo canvas.")
                }
                if orientation==0 { try writeJPEG(engine,framed,to:root.appendingPathComponent("frame-\(style)-\(label).jpg")) }
            }
        }
    }
    s=neutral; s.frameStyle=4; s.frameColor=0; s.frameWidth=0.08
    let layout=FXEngine.frameLayout(bounds:small.extent,settings:s)
    let framePixels=pixelData(engine,try engine.render(small,settings:s))
    let interior=try engine.render(small,settings:s).cropped(to:layout.photo)
        .transformed(by:CGAffineTransform(translationX:-layout.photo.minX,y:-layout.photo.minY))
    let innerPixels=pixelData(engine,interior)
    let interiorDelta=zip(innerPixels,before).map {abs($0-$1)}.max() ?? 0
    // Allow less than one 16-bit quantization step for floating-point compositing.
    guard interiorDelta<0.00001 else { throw FXError.message("Film border changed the photograph interior: \(interiorDelta)") }
    guard stride(from:3,to:framePixels.count,by:4).allSatisfy({abs(framePixels[$0]-1)<0.00001}) else { throw FXError.message("Frame has invalid alpha.") }
    print("PASS: all frame styles/orientations render, opaque canvas, unchanged photo interior with square corners")

    for index in 4...8 {
        let look=FXSettings.look(index)
        let result=try engine.render(full,settings:look)
        guard pixelData(engine,engine.previewSource(result,edge:360)).allSatisfy({$0.isFinite}) else { throw FXError.message("Reference preset produced invalid pixels.") }
        try writeJPEG(engine,result,to:root.appendingPathComponent("reference-look-\(index).jpg"))
    }
    s=neutral; s.leakAmount=1
    let leak=pixelData(engine,try engine.render(small,settings:s))
    s.intensity=0.7; s.style=3
    let combined=pixelData(engine,try engine.render(small,settings:s))
    guard zip(leak,before).contains(where: {abs($0-$1)>0.005}), zip(combined,leak).contains(where:{abs($0-$1)>0.005}) else {
        throw FXError.message("Light leak and flare cannot be combined.")
    }
    print("PASS: reference presets and independent light-leak/flare layers")

    let encoded=try JSONEncoder().encode(neutral)
    var oldObject=try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
    for key in ["densityModel","densityDepth","halationHue","halationDiffusion","ringWidth","rayAmount","leakAmount","leakPosition","leakWidth","leakRotation","leakWarmth","frameCorner","frameTexture","frameWear","frameOrientation","frameMarks","frameCaption","frameNumber","frameRed","frameGreen","frameBlue"] { oldObject.removeValue(forKey:key) }
    oldObject["version"]=1
    let legacy=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:oldObject))
    guard legacy.densityModel==0,legacy.halationHue == -1,legacy.halationDiffusion==0,legacy.frameTexture==0 else {
        throw FXError.message("Legacy preset migration failed.")
    }
    _ = try legacy.validated()
    let newRecipe=try JSONDecoder().decode(FXSettings.self,from:JSONEncoder().encode(FXSettings.look(5)))
    guard newRecipe==FXSettings.look(5) else { throw FXError.message("New settings failed to round trip.") }
    print("PASS: v1 presets decode with legacy algorithms; v2 optical/print settings round trip")

    // Richness must change saturation as well as luminance, primarily in
    // already-colourful patches. Hue is measured in the kernel's perceptual space.
    func colorMetrics(_ pixel: [Float]) -> (saturation:Float,hue:Float,peak:Float) {
        let c=pixel.map { sqrt(max(0,$0)) }
        let high=c.max()!, low=c.min()!, span=high-low
        var h:Float=0
        if span>0.000001 {
            if high==c[0] { h=(c[1]-c[2])/span }
            else if high==c[1] { h=2+(c[2]-c[0])/span }
            else { h=4+(c[0]-c[1])/span }
            if h<0 { h+=6 }
        }
        return (span/max(high,0.000001),h,high)
    }
    for rgb: [CGFloat] in [[0,0,0],[0.02,0.02,0.02],[0.5,0.5,0.5],[1,1,1],[0.8,0.76,0.74],[0.72,0.76,0.8]] {
        let source=patch(rgb), base=try firstPixel(source,neutral)
        for amount in [-1.0,-0.25,0.25,1.0] {
            s=neutral; s.density=amount
            guard zip(base,try firstPixel(source,s)).allSatisfy({abs($0-$1)<0.000003}) else {
                throw FXError.message("Richness altered a neutral or very muted colour.")
            }
        }
    }
    for rgb: [CGFloat] in [[0.8,0.2,0.1],[0.1,0.8,0.2],[0.2,0.1,0.8],[0.8,0.7,0.1],[0.8,0.1,0.7],[0.1,0.7,0.8],[0.9,0,0],[0,0.9,0],[0,0,0.9]] {
        let source=patch(rgb), base=try firstPixel(source,neutral), baseline=colorMetrics(base)
        var lastS=baseline.saturation, lastL=luma(base)
        for amount in [0.01,0.25,0.5,1.0] {
            s=neutral; s.density=amount
            let pixel=try firstPixel(source,s), m=colorMetrics(pixel)
            let hueDistance=abs(m.hue-baseline.hue)
            guard m.saturation>=lastS-0.00001,luma(pixel)<lastL,
                  min(hueDistance,6-hueDistance)<0.0001,pixel.allSatisfy({$0.isFinite && $0>=0 && $0<=1.00001}) else {
                throw FXError.message("Positive richness failed saturation, depth, hue or gamut checks.")
            }
            lastS=m.saturation; lastL=luma(pixel)
        }
        s.density = -1
        let reduced=try firstPixel(source,s), m=colorMetrics(reduced)
        guard m.saturation<baseline.saturation,luma(reduced)>luma(base),m.peak<=1.00001 else {
            throw FXError.message("Negative richness did not reduce saturation safely.")
        }
    }
    let muted=patch([0.8,0.68,0.60]), vivid=patch([0.8,0.2,0.1])
    s=neutral; s.density=0.75
    let mutedChange=abs(luma(try firstPixel(muted,s))-luma(try firstPixel(muted,neutral)))
    let vividChange=abs(luma(try firstPixel(vivid,s))-luma(try firstPixel(vivid,neutral)))
    guard vividChange>mutedChange*5 else { throw FXError.message("Richness is not selective enough for saturated regions.") }
    s=neutral; s.saturation=0; let desaturated=try firstPixel(vivid,s)
    s.density=1
    guard zip(desaturated,try firstPixel(vivid,s)).allSatisfy({abs($0-$1)<0.000003}) else {
        throw FXError.message("Richness added colour to a desaturated image.")
    }
    s=neutral; s.density=1; s.filmBlend=0
    guard pixelData(engine,try engine.render(small,settings:s))==before else { throw FXError.message("Color Blend did not bypass richness.") }
    s=neutral; s.density=0.7; s.densityDepth=0
    let independent=try firstPixel(vivid,s)
    s.densityDepth=1
    guard independent == (try firstPixel(vivid,s)) else { throw FXError.message("Legacy Highlight Depth unexpectedly changed richness.") }
    print("PASS: Richness increases subtractive saturation and depth selectively, reduces saturation in reverse, protects greys/muted colours, preserves hue, respects Color Blend, and handles pure primaries")

    let chartRect=CGRect(x:0,y:0,width:1200,height:700)
    var chart=CIImage(color:.black).cropped(to:chartRect)
    for row in 0...3 {
        for column in 0..<12 {
            let color: NSColor
            if row==3 { color=NSColor(srgbRed:Double(column)/11,green:Double(column)/11,blue:Double(column)/11,alpha:1) }
            else { color=NSColor(calibratedHue:Double(column)/12,saturation:[0.08,0.45,0.85][row],brightness:0.85,alpha:1).usingColorSpace(.sRGB)! }
            let cell=CGRect(x:column*100,y:row*175,width:100,height:175)
            chart=CIImage(color:CIColor(color:color)!).cropped(to:cell).composited(over:chart)
        }
    }
    for (label,amount) in [("minus",-1.0),("neutral",0.0),("plus",1.0)] {
        s=neutral; s.density=amount
        try writeJPEG(engine,try engine.render(chart,settings:s),to:root.appendingPathComponent("richness-\(label).jpg"),width:1200,height:700)
    }
    s=neutral; s.density=0.65
    let newEncoded=try JSONEncoder().encode(s)
    guard try JSONDecoder().decode(FXSettings.self,from:newEncoded)==s else { throw FXError.message("Richness recipe failed to round-trip.") }
    var v2=s; v2.version=2; v2.densityModel=1
    let decodedV2=try JSONDecoder().decode(FXSettings.self,from:JSONEncoder().encode(v2))
    guard decodedV2.densityModel==1,decodedV2.version==2 else { throw FXError.message("v0.3 density recipe was silently migrated.") }
    print("PASS: richness v3 recipes and earlier v2 density recipes remain distinct")

    print("ALL TESTS PASSED")
}

func filmBorderTests(_ root: URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(), full=FXEngine.demo()
    let small=engine.previewSource(full,edge:360)
    let portrait=small.transformed(by:CGAffineTransform(rotationAngle:.pi/2))
        .transformed(by:CGAffineTransform(translationX:small.extent.height,y:0))
    let names=["35mm-full-gate","120-negative","sheet-film","slide-mount"]
    for style in 7...10 {
        var s=FXSettings(); s.frameStyle=style; s.frameColor=style==10 ? 2 : 0
        s.frameWidth=style==7 ? 0.23 : style==8 ? 0.055 : style==9 ? 0.07 : 0.29
        s.frameCorner=style==10 ? 0.007 : 0.002; s.frameTexture=0.45; s.frameWear=0.1
        for source in [small,portrait] {
            for orientation in 0...2 {
                for aspect in 0...5 {
                    s.frameOrientation=orientation; s.frameAspect=aspect
                    let result=try engine.render(source,settings:s), pixels=pixelData(engine,result)
                    let cropped=FXEngine.frameSource(source,settings:s)
                    guard result.extent.width>=cropped.extent.width,result.extent.height>=cropped.extent.height,
                          pixels.allSatisfy({$0.isFinite}),
                          stride(from:3,to:pixels.count,by:4).allSatisfy({abs(pixels[$0]-1)<0.0001}) else {
                        throw FXError.message("Invalid photographic border: \(style), \(orientation), \(aspect)")
                    }
                }
            }
        }
        s.frameAspect=style==10 ? 1 : 0; s.frameOrientation=0
        try writeJPEG(engine,try engine.render(full,settings:s),to:root.appendingPathComponent(names[style-7]+".jpg"),width:1300,height:1000)
        // At zero gate wear/corner radius, the photograph's interior is not altered.
        s.frameCorner=0; s.filmEdgeRoughness=0; s.frameWear=0; s.frameMarks=false
        let layout=FXEngine.frameLayout(bounds:small.extent,settings:s)
        let inside=pixelData(engine,try engine.render(small,settings:s).cropped(to:layout.photo))
        let baseline=pixelData(engine,FXEngine.frameSource(small,settings:s))
        guard inside.count==baseline.count, zip(inside,baseline).allSatisfy({abs($0.0-$0.1)<1.0/65535.0}) else {
            throw FXError.message("A film border changed the unmasked photo interior.")
        }
        s.frameMarks=true; s.filmEdgeRoughness=0.72; s.filmFog=0.63
        let data=try JSONEncoder().encode(s)
        guard try JSONDecoder().decode(FXSettings.self,from:data)==s else { throw FXError.message("New border settings failed to round trip.") }
        print("PASS: \(names[style-7]); portrait/landscape, directions/aspects, opacity, interior, settings")
    }
    // A real 16-bit gradient with thousands of levels that cannot survive an 8-bit intermediate.
    let width=4096,height=64, space=CGColorSpace(name:CGColorSpace.rommrgb)!
    var samples=[UInt16](repeating:0,count:width*height*4)
    for y in 0..<height { for x in 0..<width {
        let i=(y*width+x)*4
        samples[i]=UInt16(24000+x*4); samples[i+1]=8000; samples[i+2]=4000; samples[i+3]=65535
    }}
    let data=samples.withUnsafeBytes { Data($0) }
    let source=CIImage(bitmapData:data,bytesPerRow:width*8,size:CGSize(width:width,height:height),format:.RGBA16,colorSpace:space)
    let input=root.appendingPathComponent("precision-source.tif")
    guard let cg=engine.context.createCGImage(source,from:source.extent,format:.RGBA16,colorSpace:space),
          let dest=CGImageDestinationCreateWithURL(input as CFURL,UTType.tiff.identifier as CFString,1,nil) else { throw FXError.message("Could not create precision fixture.") }
    CGImageDestinationAddImage(dest,cg,nil)
    guard CGImageDestinationFinalize(dest) else { throw FXError.message("Could not finish precision fixture.") }
    let quality=try FXSourceQuality.inspect(input,requireLightroomTIFF:true)
    guard quality.width==width,quality.height==height,quality.bitsPerComponent==16 else { throw FXError.message("Source quality inspection failed.") }
    for effect in 0...3 {
        var s=FXSettings()
        if effect==1 { s.density=0.75 }
        if effect==2 { s.rolloff=0.8; s.exposure=1 }
        if effect==3 {
            s.density=0.6; s.rolloff=0.5; s.shadowAmount=0.2; s.highlightAmount=0.2
            s.halation=0.2; s.bloom=0.15; s.intensity=0.15; s.leakAmount=0.1; s.grain=0.1; s.vignette=0.1
        }
        let output=root.appendingPathComponent("precision-\(effect).tif")
        try engine.save(try engine.load(input),input:input,output:output,settings:s,original:"16-bit ProPhoto RGB precision fixture")
        let props=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
        guard props.width==width,props.height==height,props.bitsPerComponent==16,props.colorProfile==quality.colorProfile else {
            throw FXError.message("Full-resolution precision/profile lost.")
        }
        let values=pixelData(engine,try engine.load(output))
        let unique=Set((0..<width).map { Int((values[$0*4]*65535).rounded()) }).count
        guard unique>1024 else { throw FXError.message("High precision collapsed to \(unique) levels in effect \(effect).") }
        let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
        guard recipe.sourceQuality==quality else { throw FXError.message("Recipe is missing the verified source quality.") }
        print("PASS: full-resolution 16-bit ProPhoto RGB, effect \(effect), \(unique) distinct gradient levels, source recorded")
    }
    for type in [UTType.jpeg,UTType.tiff] {
        let file=root.appendingPathComponent("reject-8bit-\(type.preferredFilenameExtension!)")
        guard let cg8=engine.context.createCGImage(source,from:source.extent,format:.RGBA8,colorSpace:space),
              let dest8=CGImageDestinationCreateWithURL(file as CFURL,type.identifier as CFString,1,nil) else { throw FXError.message("Could not make 8-bit fixture.") }
        CGImageDestinationAddImage(dest8,cg8,nil)
        guard CGImageDestinationFinalize(dest8) else { throw FXError.message("Could not finish 8-bit fixture.") }
        do { _=try FXSourceQuality.inspect(file,requireLightroomTIFF:true); throw FXError.message("Accepted low precision Lightroom input.") }
        catch FXError.message(let m) where m != "Accepted low precision Lightroom input." {}
    }
    print("PASS: Lightroom input rejects JPEG and 8-bit TIFF, even without a matching extension")
    print("ALL FILM BORDER AND PRECISION TESTS PASSED")
}

do {
    let args = CommandLine.arguments
    if args.count == 1 || args[1] == "--editor" || args[1] == "--job" {
        var job:FXJob?
        if args.count>2 && args[1] == "--job" {
            job=try JSONDecoder().decode(FXJob.self,from:Data(contentsOf:URL(fileURLWithPath:args[2])))
        }
        let app=NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate=FXAppDelegate(job:job,initialInput:args.count>2 && args[1] == "--editor" ? URL(fileURLWithPath:args[2]) : nil)
        app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }
    guard args.count >= 3 else { throw FXError.message("Analogue Atelier renderer. Use from Lightroom, or --self-test <folder>, --defaults <json>, --demo <tif>, --render <job.json>.") }
    switch args[1] {
    case "--frame-canvas-tests": try frameCanvasTests(URL(fileURLWithPath:args[2]))
    case "--batch-filmstrip-tests": try batchFilmstripTests(URL(fileURLWithPath:args[2]))
    case "--finish-amount-tests": try finishAmountTests(URL(fileURLWithPath:args[2]))
    case "--subject-tests": try subjectTests(URL(fileURLWithPath:args[2]))
    case "--subject-photo-test":
        guard args.count>3 else {throw FXError.message("Provide photo and test output folder.")}
        try subjectPhotoTest(URL(fileURLWithPath:args[2]),URL(fileURLWithPath:args[3]))
    case "--creative-tests": try creativeTests(URL(fileURLWithPath:args[2]))
    case "--lens-motion-tests": try lensMotionTests(URL(fileURLWithPath:args[2]))
    case "--inspect-recipe", "--render-job", "--workflow-home", "--commit-state", "--copy-settings", "--check-output": try FXWorkflow.run(args[1],path:args[2])
    case "--prism-tests": try prismTests(URL(fileURLWithPath:args[2]))
    case "--flare-tests": try flareTests(URL(fileURLWithPath:args[2]))
    case "--optics-tests": try opticsTests(URL(fileURLWithPath:args[2]))
    case "--recovery-tests": try recoveryTests(URL(fileURLWithPath:args[2]))
    case "--finish-tests": try finishTests(URL(fileURLWithPath:args[2]))
    case "--workflow-tests": try workflowTests(URL(fileURLWithPath:args[2]))
    case "--feature-tests": try featureTests(URL(fileURLWithPath:args[2]))
    case "--film-tests": try filmBorderTests(URL(fileURLWithPath:args[2]))
    case "--self-test": try selfTest(URL(fileURLWithPath:args[2]))
    case "--defaults":
        let encoder=JSONEncoder(); encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        try encoder.encode(FXSettings()).write(to:URL(fileURLWithPath:args[2]))
    case "--demo":
        let engine=try FXEngine()
        try engine.save(FXEngine.demo(),input:nil,output:URL(fileURLWithPath:args[2]),settings:FXSettings(),original:"Dunkelkammer test scene")
    case "--render":
        let job=try JSONDecoder().decode(RenderRequest.self,from:Data(contentsOf:URL(fileURLWithPath:args[2])))
        let settings=try job.settings.validated(), engine=try FXEngine()
        let input=URL(fileURLWithPath:job.input), output=URL(fileURLWithPath:job.output)
        if job.preview {
            let full=try engine.load(input),source=engine.previewSource(full)
            let prepared=try engine.subjects.prepare(settings,source:full,identity:job.original,engine:engine)
            try writeJPEG(engine,try engine.render(source,settings:prepared,identity:job.original),to:output)
        } else { try engine.save(try engine.load(input),input:input,output:output,settings:settings,original:job.original) }
    default: throw FXError.message("Unknown renderer command.")
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription+"\n").utf8))
    exit(1)
}
