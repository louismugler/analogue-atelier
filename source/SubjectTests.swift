import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

func subjectTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let e=try FXEngine(), source=e.previewSource(FXEngine.demo(),edge:240), b=source.extent
    func check(_ condition:Bool,_ message:String) throws {
        guard condition else {throw FXError.message("Subject test: "+message)}
    }
    func fails(_ message:String,_ action:() throws -> Void) throws {
        do {try action()} catch {return}
        throw FXError.message("Subject test accepted "+message)
    }
    let key=try e.subjects.fingerprint(source,identity:"fixture",engine:e)
    let mask=CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:b.width/2,height:b.height))
        .composited(over:CIImage(color:.black).cropped(to:b))
    var s=FXSettings();s.subject.enabled=true;s.subject.feather=0
    s.subject.bitmap=try e.subjects.encode(mask,key:key,manual:true,engine:e)
    let before=pixelData(e,source), matte=pixelData(e,try e.subjects.mask(s.subject,bounds:b)!)
    try check(try e.subjects.prepare(s,source:source,identity:"fixture",engine:e)==s,"same-photo matte changed")
    try fails("a painted mask on a different photo") {_=try e.subjects.prepare(s,source:source,identity:"other",engine:e)}
    let changed=source.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:0.3])
    try check(try e.subjects.fingerprint(changed,identity:"fixture",engine:e) != key,"changed development did not invalidate mask")
    try check(try e.subjects.fingerprint(source.cropped(to:CGRect(x:0,y:0,width:200,height:100)),identity:"fixture",engine:e) != key,"crop did not invalidate mask")
    for effect in 0..<7 {
        var look=s
        switch effect {
        case 0:look.exposure=0.8;look.subject.color=2
        case 1:look.optics.mode=5;look.optics.amount=1;look.optics.radius=0.04;look.optics.swirl=1;look.subject.lens=2
        case 2:look.motion.mode=4;look.motion.amount=1;look.motion.length=0.2;look.subject.motion=2
        case 3:look.prism.mode=1;look.prism.amount=0.8;look.subject.prism=2
        case 4:look.bloom=0.8;look.bloomThreshold=0.1;look.subject.bloom=2
        case 5:look.halation=1;look.halationThreshold=0.1;look.subject.halation=2
        default:look.intensity=1;look.leakAmount=0.5;look.subject.light=2
        }
        let pixels=pixelData(e,try e.render(source,settings:look))
        var protectedDelta:Float=0, changedOutside:Float=0
        for i in stride(from:0,to:pixels.count,by:4) {
            let d=(0..<3).map{abs(pixels[i+$0]-before[i+$0])}.max()!
            if matte[i]>0.999 {protectedDelta=max(protectedDelta,d)}
            if matte[i]<0.001 {changedOutside=max(changedOutside,d)}
        }
        try check(protectedDelta<0.00001 && changedOutside>0.00001,"effect \(effect) failed isolation: \(protectedDelta), \(changedOutside)")
        try writeJPEG(e,try e.render(source,settings:look),to:root.appendingPathComponent("target-\(effect).jpg"))
    }
    // Brush positions use photo coordinates from the top, independently of frames.
    var painted=s
    painted.subject.bitmap=try e.subjects.blank(source,identity:"fixture",engine:e)
    painted.subject.strokes=[FXSubjectStroke(points:[.init(x:0.75,y:0.2)],radius:0.08,erase:false)]
    let brushed=try e.subjects.mask(painted.subject,bounds:b)!
    func value(_ image:CIImage,_ x:Double,_ y:Double)->Float {
        pixelData(e,image.cropped(to:CGRect(x:x*b.width,y:(1-y)*b.height,width:1,height:1)))[0]
    }
    try check(value(brushed,0.75,0.2)>0.95 && value(brushed,0.75,0.8)<0.01,"brush was vertically flipped")
    painted.subject.strokes.append(.init(points:[.init(x:0.75,y:0.2)],radius:0.03,erase:true))
    try check(value(try e.subjects.mask(painted.subject,bounds:b)!,0.75,0.2)<0.01,"subtract brush failed")
    var subjectOnly=s;subjectOnly.exposure=0.8;subjectOnly.subject.color=1
    let subjectPixels=pixelData(e,try e.render(source,settings:subjectOnly))
    for i in stride(from:0,to:subjectPixels.count,by:4) where matte[i]<0.001 {
        try check(abs(subjectPixels[i]-before[i])<0.00001,"subject-only changed background")
    }
    var disabled=subjectOnly;disabled.subject.enabled=false
    var plain=disabled;plain.subject=FXSubjectSettings()
    try check(pixelData(e,try e.render(source,settings:disabled))==pixelData(e,try e.render(source,settings:plain)),"disabled selection changed output")
    var legacy=FXSettings();legacy.version=10
    var legacyJSON=try JSONSerialization.jsonObject(with:JSONEncoder().encode(legacy)) as! [String:Any]
    legacyJSON.removeValue(forKey:"subject")
    let restored=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacyJSON))
    try check(restored.subject==FXSubjectSettings(),"old recipes are not neutral")
    var bad=s;bad.subject.feather = .nan
    try fails("NaN"){_=try bad.validated()}
    bad=s;bad.version=10
    try fails("old version with new effects"){_=try bad.validated()}
    bad=s;bad.subject.bitmap!.png=Data([1,2,3])
    try fails("corrupt matte"){_=try bad.validated()}
    var round=s;round.subject.strokes=painted.subject.strokes
    round.snapshots=[FXLookSnapshot(name:"Subject",settings:round)]
    let restoredRound=try JSONDecoder().decode(FXSettings.self,from:JSONEncoder().encode(round))
    try check(try restoredRound.validated()==round,"snapshot/recipe mask round trip failed")
    let draft=FXDraft(original:"fixture",originalUUID:nil,settings:round)
    let draftStore=FXDraftStore(url:root.appendingPathComponent("recovery.json"))
    try draftStore.flush(draft)
    try check(try draftStore.read(original:"fixture",uuid:nil)?.settings==round,"recovery lost mask")
    try draftStore.clear()
    print("PASS: all seven effect targets, subject/background isolation, disabled neutrality, brush orientation/subtract, content/crop identity, validation, old recipes, snapshots and recovery")
    let w=4096,h=64,space=CGColorSpace(name:CGColorSpace.rommrgb)!
    var samples=[UInt16](repeating:65535,count:w*h*4)
    for y in 0..<h {for x in 0..<w {
        let i=(y*w+x)*4;samples[i]=UInt16(18000+x*5);samples[i+1]=8000;samples[i+2]=4000
    }}
    let data=samples.withUnsafeBytes{Data($0)}
    let gradient=CIImage(bitmapData:data,bytesPerRow:w*8,size:CGSize(width:w,height:h),format:.RGBA16,colorSpace:space)
    let input=root.appendingPathComponent("precision-source.tif"),output=root.appendingPathComponent("precision-result.tif")
    try e.context.writeTIFFRepresentation(of:gradient,to:input,format:.RGBA16,colorSpace:space,options:[:])
    let full=try e.load(input)
    var precision=FXSettings();precision.density=0.6;precision.rolloff=0.35
    precision.subject.enabled=true;precision.subject.color=2;precision.subject.feather=0
    let k=try e.subjects.fingerprint(full,identity:"precision",engine:e)
    let smallBounds=CGRect(x:0,y:0,width:2048,height:32)
    let left=CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:512,height:32))
        .composited(over:CIImage(color:.black).cropped(to:smallBounds))
    precision.subject.bitmap=try e.subjects.encode(left,key:k,manual:true,engine:e)
    let originalBytes=try Data(contentsOf:input)
    try e.save(full,input:input,output:output,settings:precision,original:"precision")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    let values=pixelData(e,try e.load(output))
    let unique=Set((1024..<w).map{Int((values[$0*4]*65535).rounded())}).count
    try check(quality.width==w && quality.height==h && quality.bitsPerComponent==16 && unique>1024,
              "subject-aware colour collapsed precision or dimensions: \(unique) levels")
    try check(try Data(contentsOf:input)==originalBytes,"source was modified")
    print("PASS: subject-aware Richness/roll-off keeps \(unique) distinct levels in a full-resolution 4096 × 64 16-bit ProPhoto TIFF")
}

func subjectPhotoTest(_ input:URL,_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let e=try FXEngine()
    // A disposable analysis fixture only; never included in the distribution.
    let source=try smallSource(e,url:input)
    var s=FXSettings();s.subject.enabled=true
    s=try e.subjects.prepare(s,source:source,identity:"portrait-test",engine:e)
    try s.validated().subject.bitmap!.png.write(to:root.appendingPathComponent("automatic-mask.png"))
    try writeJPEG(e,source,to:root.appendingPathComponent("source-preview.jpg"))
    try writeJPEG(e,try e.subjects.overlay(source,settings:s.subject,photo:source.extent),to:root.appendingPathComponent("selection-preview.jpg"))
    s.optics.mode=5;s.optics.amount=0.85;s.optics.radius=0.025;s.optics.swirl=0.8
    s.subject.strokes=[.init(points:[.init(x:0.02,y:0.02)],radius:0.01,erase:true)]
    let again=try e.subjects.prepare(s,source:source,identity:"portrait-test",engine:e)
    guard again==s else {throw FXError.message("Saved photo mask was regenerated.")}
    let second=source.transformed(by:CGAffineTransform(scaleX:-1,y:1))
        .transformed(by:CGAffineTransform(translationX:source.extent.width,y:0))
    let other=try e.subjects.prepare(s,source:second,identity:"second-photo",engine:e)
    guard other.subject.bitmap?.key != s.subject.bitmap?.key,other.subject.strokes.isEmpty,
          other.subject.bitmap?.png != s.subject.bitmap?.png else {throw FXError.message("Batch selection reused the first photo's mask.")}
    try writeJPEG(e,try e.render(source,settings:s),to:root.appendingPathComponent("subject-helios.jpg"))
    var motion=s;motion.optics.mode=0;motion.motion.mode=1;motion.motion.amount=1;motion.motion.length=0.08
    try writeJPEG(e,try e.render(source,settings:motion),to:root.appendingPathComponent("subject-motion.jpg"))
    // Lossless source fixture proves the actual Save/recipe path retains matte,
    // dimensions and profile at 16 bits, independently of display JPEGs above.
    let fixture=root.appendingPathComponent("source.tif")
    let space=CGColorSpace(name:CGColorSpace.rommrgb)!
    let cg=e.context.createCGImage(source,from:source.extent,format:.RGBA16,colorSpace:space)!
    let dst=CGImageDestinationCreateWithURL(fixture as CFURL,UTType.tiff.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dst,cg,nil)
    guard CGImageDestinationFinalize(dst) else {throw FXError.message("Photo fixture failed.")}
    let photo=try e.load(fixture)
    // Fingerprint includes pixel content; prepare for this exact source fixture.
    motion.subject.bitmap=nil;motion.subject.strokes=[]
    motion=try e.subjects.prepare(motion,source:photo,identity:"portrait-test",engine:e)
    let before=try Data(contentsOf:fixture), out=root.appendingPathComponent("result.tif")
    try e.save(photo,input:fixture,output:out,settings:motion,original:"portrait-test")
    let saved=try FXWorkflow.settings(at:out.path+".dunkelkammer.json")
    let quality=try FXSourceQuality.inspect(out,requireLightroomTIFF:true)
    let inputQuality=try FXSourceQuality.inspect(fixture,requireLightroomTIFF:true)
    guard saved==motion, quality.width==inputQuality.width,quality.height==inputQuality.height,
          quality.colorProfile==inputQuality.colorProfile,try Data(contentsOf:fixture)==before else {
        throw FXError.message("Subject-aware export/recipe/profile/source preservation failed.")
    }
    try FXWorkflow.writeSettings(motion,to:root.appendingPathComponent("settings.json").path)
    let black=CIImage(color:.black).cropped(to:source.extent)
    var empty=FXSettings();empty.subject.enabled=true
    do {
        _=try e.subjects.prepare(empty,source:black,identity:"empty",engine:e)
        throw FXError.message("Empty scene unexpectedly had a subject; inspect detector.")
    } catch FXError.message(let text) where !text.contains("unexpectedly") {}
    print("PASS: real-photo Vision detection, repeatable saved matte, independent batch mask, cleared per-photo strokes, 16-bit ProPhoto export/recipe, source preservation and empty-scene error")
}
