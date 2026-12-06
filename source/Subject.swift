import AppKit
import CoreImage
import Vision
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct FXSubjectStroke: Codable, Equatable {
    var points: [FXPathPoint]
    var radius: Double // Fraction of the short photo side, not the framed canvas.
    var erase: Bool
}

struct FXSubjectBitmap: Codable, Equatable {
    var key: String
    var png: Data
    var width: Int
    var height: Int
    var manual: Bool
}

struct FXSubjectSettings: Codable, Equatable {
    var enabled = false
    // 0 = entire image, 1 = subject, 2 = background.
    var color = 0
    var lens = 2
    var motion = 2
    var prism = 0
    var bloom = 0
    var halation = 0
    var light = 0
    var feather = 0.003
    var expansion = 0.0
    var bitmap: FXSubjectBitmap?
    var strokes = [FXSubjectStroke]()

    func validate() throws {
        guard [color,lens,motion,prism,bloom,halation,light].allSatisfy({(0...2).contains($0)}),
              (0...0.03).contains(feather), (-0.03...0.03).contains(expansion),
              strokes.count <= 256 else { throw FXError.message("Invalid subject selection settings.") }
        for stroke in strokes {
            guard (1...512).contains(stroke.points.count), (0.002...0.15).contains(stroke.radius),
                  stroke.points.allSatisfy({(0...1).contains($0.x) && (0...1).contains($0.y)}) else {
                throw FXError.message("A subject brush stroke is invalid.")
            }
        }
        if let bitmap {
            guard bitmap.key.count == 64, bitmap.key.allSatisfy({$0.isHexDigit}),
                  (1...2048).contains(bitmap.width), (1...2048).contains(bitmap.height),
                  !bitmap.png.isEmpty, bitmap.png.count <= 20 * 1024 * 1024,
                  let src=CGImageSourceCreateWithData(bitmap.png as CFData,nil),
                  CGImageSourceGetType(src) as String? == UTType.png.identifier,
                  let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                  props[kCGImagePropertyPixelWidth] as? Int == bitmap.width,
                  props[kCGImagePropertyPixelHeight] as? Int == bitmap.height else {
                throw FXError.message("The saved subject mask is damaged or too large.")
            }
        } else if !strokes.isEmpty { throw FXError.message("Brush corrections need a subject mask.") }
    }
}

/// Subject detection sees a bounded, oriented analysis image. The photograph
/// itself always stays in the existing full-resolution floating-point pipeline.
/// Store the actual matte in recipes, so model/OS updates cannot alter a re-edit.
final class FXSubjectEngine {
    private var cachedBitmap: FXSubjectBitmap?
    private var cachedSettings: FXSubjectSettings?
    private var cachedComposite: CIImage?
    private let lock = NSRecursiveLock()
    private let blendKernel: CIColorKernel
    private let overlayKernel: CIColorKernel

    init() throws {
        guard let blend=CIColorKernel(source:"""
        kernel vec4 subjectBlend(__sample a, __sample b, __sample mask, float target) {
            float w=clamp(mask.r,0.0,1.0);
            if (target>1.5) {w=1.0-w;}
            return mix(a,b,w);
        }
        """), let overlay=CIColorKernel(source:"""
        kernel vec4 subjectOverlay(__sample image, __sample mask) {
            return vec4(mix(image.rgb,vec3(0.85,0.04,0.35),clamp(mask.r,0.0,1.0)*0.48),image.a);
        }
        """) else {throw FXError.message("Could not prepare subject-aware effects.")}
        blendKernel=blend;overlayKernel=overlay
    }

    func fingerprint(_ image:CIImage, identity:String, engine:FXEngine) throws -> String {
        let thumb=engine.previewSource(image,edge:128), bounds=thumb.extent.integral
        var bytes=[UInt8](repeating:0,count:Int(bounds.width*bounds.height)*4)
        bytes.withUnsafeMutableBytes {
            engine.context.render(thumb,toBitmap:$0.baseAddress!,rowBytes:Int(bounds.width)*4,
                                  bounds:bounds,format:.RGBA8,colorSpace:engine.displaySpace)
        }
        var hash=SHA256()
        hash.update(data:Data("subject-v1|\(identity)|\(image.extent.width)|\(image.extent.height)|".utf8))
        hash.update(data:Data(bytes))
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }

    func encode(_ image:CIImage, key:String, manual:Bool, engine:FXEngine) throws -> FXSubjectBitmap {
        let bounds=image.extent.integral
        guard let cg=engine.context.createCGImage(image,from:bounds,format:.RGBA8,
                                                  colorSpace:CGColorSpace(name:CGColorSpace.linearSRGB)),
              let data=CFDataCreateMutable(nil,0),
              let dest=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else {
            throw FXError.message("Could not store the subject selection.")
        }
        CGImageDestinationAddImage(dest,cg,nil)
        guard CGImageDestinationFinalize(dest) else {throw FXError.message("Could not save the subject mask.")}
        return FXSubjectBitmap(key:key,png:data as Data,width:cg.width,height:cg.height,manual:manual)
    }

    func blank(_ source:CIImage, identity:String, engine:FXEngine) throws -> FXSubjectBitmap {
        let key=try fingerprint(source,identity:identity,engine:engine)
        let bounds=engine.previewSource(source,edge:2048).extent.integral
        return try encode(CIImage(color:.black).cropped(to:bounds),key:key,manual:true,engine:engine)
    }

    func prepare(_ settings:FXSettings, source:CIImage, identity:String, engine:FXEngine,
                 force:Bool=false, includeBypassed:Bool=false) throws -> FXSettings {
        guard settings.subject.enabled, settings.hasEnabledFinish || force || includeBypassed else {return settings}
        let source=FXEngine.frameSource(source,settings:settings)
        lock.lock();defer {lock.unlock()}
        let key=try fingerprint(source,identity:identity,engine:engine)
        if !force, settings.subject.bitmap?.key == key {return settings}
        // A manually painted matte must never be silently reused on another
        // photograph. Automatic masks can be regenerated independently per item.
        if settings.subject.bitmap?.manual == true && settings.subject.bitmap?.key != key && !force {
            throw FXError.message("This painted subject mask belongs to another photo or crop. Choose Detect Subject for automatic batch selection, or Paint from Empty on this photo.")
        }
        var next=settings
        if !force, let bitmap=cachedBitmap, bitmap.key==key {next.subject.bitmap=bitmap}
        else {
            guard #available(macOS 14.0, *) else {throw FXError.message("Automatic subject selection requires macOS 14 or later. Use Paint from Empty instead.")}
            let analysis=engine.previewSource(source,edge:2048)
            guard let cg=engine.context.createCGImage(analysis,from:analysis.extent.integral,format:.RGBA8,colorSpace:engine.displaySpace) else {
                throw FXError.message("Could not prepare the photo for subject selection.")
            }
            let handler=VNImageRequestHandler(cgImage:cg,options:[:])
            let request=VNGenerateForegroundInstanceMaskRequest()
            request.revision=VNGenerateForegroundInstanceMaskRequestRevision1
            do {
                try handler.perform([request])
                guard let observation=request.results?.first, !observation.allInstances.isEmpty else {
                    throw FXError.message("No clear subject was found. Paint a selection with Paint from Empty, or switch Subject-Aware Effects off.")
                }
                let buffer=try observation.generateScaledMaskForImage(forInstances:observation.allInstances,from:handler)
                let mask=CIImage(cvPixelBuffer:buffer,options:[.colorSpace:NSNull()])
                next.subject.bitmap=try encode(mask,key:key,manual:false,engine:engine)
                cachedBitmap=next.subject.bitmap
            } catch {
                throw FXError.message("Subject detection could not finish. Use Paint from Empty, retry Detect Subject, or switch Subject-Aware Effects off.\n\n\(error.localizedDescription)")
            }
        }
        next.version=12
        next.subject.strokes=[] // Corrections are specific to the old photograph.
        return next
    }

    func mask(_ settings:FXSubjectSettings, bounds:CGRect) throws -> CIImage? {
        guard settings.enabled else {return nil}
        lock.lock();defer {lock.unlock()}
        guard let bitmap=settings.bitmap else {throw FXError.message("Select or paint a subject before applying subject-aware effects.")}
        let composite:CIImage
        if cachedSettings==settings, let image=cachedComposite {composite=image}
        else {
            guard let source=CGImageSourceCreateWithData(bitmap.png as CFData,nil),
                  let cg=CGImageSourceCreateImageAtIndex(source,0,nil),
                  let ctx=CGContext(data:nil,width:bitmap.width,height:bitmap.height,bitsPerComponent:8,bytesPerRow:bitmap.width,
                                    space:CGColorSpace(name:CGColorSpace.linearGray)!,bitmapInfo:CGImageAlphaInfo.none.rawValue) else {
                throw FXError.message("Could not read the saved subject mask.")
            }
            let box=CGRect(x:0,y:0,width:bitmap.width,height:bitmap.height)
            ctx.draw(cg,in:box)
            ctx.setLineCap(.round);ctx.setLineJoin(.round)
            let unit=Double(min(bitmap.width,bitmap.height))
            for stroke in settings.strokes {
                ctx.setStrokeColor(gray:stroke.erase ? 0:1,alpha:1)
                ctx.setFillColor(gray:stroke.erase ? 0:1,alpha:1)
                let points=stroke.points.map{CGPoint(x:$0.x*Double(bitmap.width),y:(1-$0.y)*Double(bitmap.height))}
                let radius=stroke.radius*unit
                if points.count==1 {
                    ctx.fillEllipse(in:CGRect(x:points[0].x-radius,y:points[0].y-radius,width:radius*2,height:radius*2))
                } else {
                    ctx.setLineWidth(radius*2);ctx.beginPath();ctx.addLines(between:points);ctx.strokePath()
                }
            }
            guard let result=ctx.makeImage() else {throw FXError.message("Could not refine the subject selection.")}
            composite=CIImage(cgImage:result,options:[.colorSpace:NSNull()])
            cachedSettings=settings;cachedComposite=composite
        }
        var result=composite.transformed(by:CGAffineTransform(scaleX:bounds.width/composite.extent.width,y:bounds.height/composite.extent.height))
            .transformed(by:CGAffineTransform(translationX:bounds.minX,y:bounds.minY))
        let unit=min(bounds.width,bounds.height)
        if settings.expansion != 0 {
            result=result.clampedToExtent().applyingFilter(settings.expansion>0 ? "CIMorphologyMaximum":"CIMorphologyMinimum",
                                                          parameters:[kCIInputRadiusKey:abs(settings.expansion)*unit]).cropped(to:bounds)
        }
        if settings.feather>0 {result=result.clampedToExtent().applyingGaussianBlur(sigma:settings.feather*unit).cropped(to:bounds)}
        return result.cropped(to:bounds)
    }

    func blend(_ original:CIImage,_ effect:CIImage,mask:CIImage?,target:Int) throws -> CIImage {
        guard target != 0, let mask else {return effect}
        guard let result=blendKernel.apply(extent:original.extent,arguments:[original,effect,mask,Double(target)]) else {
            throw FXError.message("Subject-aware compositing failed.")
        }
        return result
    }

    func overlay(_ image:CIImage,settings:FXSubjectSettings,photo:CGRect) throws -> CIImage {
        guard let matte=try mask(settings,bounds:photo) else {return image}
        let clear=CIImage(color:.black).cropped(to:image.extent)
        let framed=matte.composited(over:clear).cropped(to:image.extent)
        guard let result=overlayKernel.apply(extent:image.extent,arguments:[image,framed]) else {return image}
        return result
    }
}
