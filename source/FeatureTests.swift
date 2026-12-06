import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

func featureTests(_ root: URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine()
    func check(_ ok: Bool, _ message: String) throws {
        guard ok else { throw FXError.message(message) }
    }
    let image=engine.previewSource(FXEngine.demo(),edge:300),base=pixelData(engine,image)
    try check(base.contains(where:{$0>0.05}),"Graphics service returned an empty fixture.")
    let neutral=FXSettings()
    try check(try pixelData(engine,engine.render(image,settings:neutral))==base,"New defaults changed pixels.")
    var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(neutral)) as! [String:Any]
    for key in ["grainShadows","grainMidtones","grainHighlights","negativeLook","negativeAmount","paperLook","paperAmount","printerCyan","printerMagenta","printerYellow","colorMask","bloomMask","halationMask","borderScan","scanLeft","scanRight","scanTop","scanBottom","scanRotation","scanUsesAlpha"] { legacy.removeValue(forKey:key) }
    legacy["version"]=3
    let decoded=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacy))
    try check(try pixelData(engine,engine.render(image,settings:decoded))==base,"Older recipes are not neutral.")
    print("PASS: neutral defaults and pre-v4 recipes preserve pixels")

    for negative in 0...3 { for paper in 0...3 where negative+paper>0 {
        var s=neutral;s.negativeLook=negative;s.paperLook=paper
        let values=pixelData(engine,try engine.render(image,settings:s))
        try check(values.allSatisfy({$0.isFinite}) && zip(values,base).contains(where:{abs($0-$1)>0.001}),"A negative/paper look is invalid or invisible.")
        s.filmBlend=0
        try check(try pixelData(engine,engine.render(image,settings:s))==base,"Film Blend zero did not bypass profiles.")
    }}
    print("PASS: all 15 negative/paper combinations, finite output and zero-blend bypass")
    let grey=CIImage(color:CIColor(red:0.18,green:0.18,blue:0.18,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:0,y:0,width:64,height:64))
    var s=neutral;s.printerCyan=1;s.printerMagenta=1;s.printerYellow=1
    let lights=pixelData(engine,try engine.render(grey,settings:s))
    try check(abs(lights[0]-0.09)<0.00002 && abs(lights[0]-lights[1])<0.00002 && abs(lights[1]-lights[2])<0.00002,"Equal printer lights failed a neutral one-stop attenuation.")
    for channel in 0...2 {
        s=neutral
        if channel==0 { s.printerCyan=1 };if channel==1 { s.printerMagenta=1 };if channel==2 { s.printerYellow=1 }
        let p=pixelData(engine,try engine.render(grey,settings:s))
        try check(abs(p[channel]-0.09)<0.00002 && abs(p[(channel+1)%3]-0.18)<0.00002,"A printer light affected the wrong channel.")
    }
    print("PASS: CMY printer lights control the intended channels in linear light")

    for effect in 0...2 { for shape in 1...2 {
        s=neutral
        if effect==0 { s.exposure=0.8;s.negativeLook=1;s.paperLook=2 }
        if effect==1 { s.bloom=0.7 }
        if effect==2 { s.halation=0.8;s.halationRadius=0.025 }
        let full=pixelData(engine,try engine.render(image,settings:s))
        var mask=FXMask();mask.shape=shape;mask.x=0.5;mask.y=0.5;mask.radiusX=0.25;mask.radiusY=0.3;mask.feather=0.4
        if effect==0 { s.colorMask=mask };if effect==1 { s.bloomMask=mask };if effect==2 { s.halationMask=mask }
        let masked=pixelData(engine,try engine.render(image,settings:s))
        mask.inverted=true
        if effect==0 { s.colorMask=mask };if effect==1 { s.bloomMask=mask };if effect==2 { s.halationMask=mask }
        let inverse=pixelData(engine,try engine.render(image,settings:s))
        let error=zip(zip(masked,inverse),zip(base,full)).map { abs($0.0+$0.1-$1.0-$1.1) }.max() ?? 1
        try check(error<0.0001,"Mask and inverse do not reconstruct the full \(effect) effect: \(error)")
        // Both masks exclude the bottom-left corner at these settings.
        try check(abs(masked[0]-base[0])<0.000001,"A mask altered an excluded pixel.")
        try check(zip(masked,full).contains(where:{abs($0-$1)>0.00001}),"The mask has no visible effect.")
    }}
    print("PASS: radial/linear colour, bloom and halation masks; excluded pixels and complementary inversion")

    for tone in 0...2 {
        let value:CGFloat=[0.01,0.2025,0.96][tone]
        let patch=CIImage(color:CIColor(red:value,green:value,blue:value,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:0,y:0,width:128,height:128))
        s=neutral;s.grain=0.8;s.grainShadows=0;s.grainMidtones=0;s.grainHighlights=0
        let zero=pixelData(engine,try engine.render(patch,settings:s)),clean=pixelData(engine,patch)
        try check(zip(zero,clean).allSatisfy({abs($0-$1)<0.000001}),"Zero tonal grain changed the image.")
        if tone==0 { s.grainShadows=1 };if tone==1 { s.grainMidtones=1 };if tone==2 { s.grainHighlights=1 }
        let values=pixelData(engine,try engine.render(patch,settings:s))
        try check(zip(values,clean).contains(where:{abs($0-$1)>0.0002}),"Grain missing from tonal range \(tone).")
        try check(try values==pixelData(engine,engine.render(patch,settings:s)),"Tonal grain is not deterministic.")
    }
    print("PASS: independent tonal grain, zero-grain bypass and deterministic pattern")

    // An asymmetric, generated scan fixture verifies insets, opacity, rotation and portability.
    let sw=400,sh=300
    var scanBytes=[UInt8](repeating:0,count:sw*sh*4)
    for y in 0..<sh { for x in 0..<sw {
        let i=(y*sw+x)*4
        scanBytes[i]=UInt8(80+x%50);scanBytes[i+1]=UInt8(45+y%40);scanBytes[i+2]=20
        scanBytes[i+3]=(x>=40 && x<360 && y>=60 && y<220) ? 0:255
        if scanBytes[i+3]==0 { scanBytes[i]=0;scanBytes[i+1]=0;scanBytes[i+2]=0 }
    }}
    let bitmap=CIImage(bitmapData:Data(scanBytes),bytesPerRow:sw*4,size:CGSize(width:sw,height:sh),format:.RGBA8,colorSpace:engine.displaySpace)
    let scanURL=root.appendingPathComponent("generated-border-fixture.png")
    guard let cg=engine.context.createCGImage(bitmap,from:bitmap.extent,format:.RGBA8,colorSpace:engine.displaySpace),
          let dest=CGImageDestinationCreateWithURL(scanURL as CFURL,UTType.png.identifier as CFString,1,nil) else { throw FXError.message("Could not make scan fixture.") }
    CGImageDestinationAddImage(dest,cg,nil);try check(CGImageDestinationFinalize(dest),"Could not save scan fixture.")
    let scan=try FXBorderScan.read(scanURL)
    guard let found=try engine.features.opening(scan,engine:engine) else { throw FXError.message("Transparent scan opening was not found.") }
    try check(abs(found.0-0.1)<0.01 && abs(found.1-0.1)<0.01 && abs(found.2-0.2)<0.01 && abs(found.3-80.0/300)<0.01,"Scan opening orientation is wrong: \(found)")
    s=neutral;s.frameStyle=11;s.borderScan=scan;s.scanLeft=0.1;s.scanRight=0.1;s.scanTop=0.2;s.scanBottom=80.0/300;s.scanUsesAlpha=true
    for rotation in 0...3 {
        let photo=rotation%2==0 ? CGRect(x:0,y:0,width:320,height:160):CGRect(x:0,y:0,width:160,height:320)
        let opaque=CIImage(color:CIColor(red:0.18,green:0.18,blue:0.18,colorSpace:engine.workingSpace)!).cropped(to:photo)
        let layout=FXEngine.frameLayout(bounds:photo,settings:s)
        let rendered=try engine.render(opaque,settings:s)
        try check(layout.photo.size==photo.size,"Scan resized the photo.")
        try check(rendered.extent.size==CGSize(width:rotation%2==0 ? 400:300,height:rotation%2==0 ? 300:400),"Scan rotation produced wrong dimensions.")
        let interior=pixelData(engine,rendered.cropped(to:layout.photo.insetBy(dx:2,dy:2)))
        try check(stride(from:0,to:interior.count,by:4).allSatisfy({abs(interior[$0]-0.18)<0.00001 && abs(interior[$0+3]-1)<0.00001}),"Transparent border altered photo interior at rotation \(rotation); extent \(layout), values \(interior.prefix(12)).")
        let all=pixelData(engine,rendered)
        try check(stride(from:3,to:all.count,by:4).allSatisfy({abs(all[$0]-1)<0.00001}),"Border output is not opaque.")
        let l=s.scanLeft,r=s.scanRight,t=s.scanTop,b=s.scanBottom
        s.scanLeft=b;s.scanRight=t;s.scanTop=l;s.scanBottom=r;s.scanRotation=(s.scanRotation+1)%4
    }
    var opaqueBytes=scanBytes
    for i in stride(from:3,to:opaqueBytes.count,by:4) { opaqueBytes[i]=255 }
    let opaqueScan=CIImage(bitmapData:Data(opaqueBytes),bytesPerRow:sw*4,size:CGSize(width:sw,height:sh),format:.RGBA8,colorSpace:engine.displaySpace)
    let opaqueURL=root.appendingPathComponent("opaque-border-fixture.tif")
    try engine.context.writeTIFFRepresentation(of:opaqueScan,to:opaqueURL,format:.RGBA8,colorSpace:engine.displaySpace,options:[:])
    s.borderScan=try FXBorderScan.read(opaqueURL);s.scanUsesAlpha=false
    try check(try engine.features.opening(s.borderScan!,engine:engine)==nil,"Opaque scan incorrectly treated as transparent.")
    let source=CIImage(color:CIColor(red:0.18,green:0.18,blue:0.18,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:0,y:0,width:320,height:160))
    let layout=FXEngine.frameLayout(bounds:source.extent,settings:s)
    let interior=pixelData(engine,try engine.render(source,settings:s).cropped(to:layout.photo.insetBy(dx:2,dy:2)))
    try check(stride(from:0,to:interior.count,by:4).allSatisfy({abs(interior[$0]-0.18)<0.00001}),"Manual opening did not clear the scan centre.")
    let encoded=try JSONEncoder().encode(s)
    let portable=try JSONDecoder().decode(FXSettings.self,from:encoded).validated()
    try check(portable==s,"Scan and new settings failed to round-trip.")
    try FileManager.default.removeItem(at:opaqueURL)
    _=try pixelData(engine,engine.render(source,settings:portable))
    var damaged=portable;damaged.borderScan!.width+=1
    do { _=try engine.render(source,settings:damaged);throw FXError.message("Accepted incorrect scan dimensions.") }
    catch FXError.message(let m) where m != "Accepted incorrect scan dimensions." {}
    print("PASS: scan detection, asymmetric rotation, alpha/manual openings, unscaled photo, embedded preset and corrupt-scan rejection")

    let dark=CIImage(color:CIColor(red:0,green:0,blue:0,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:0,y:0,width:4,height:4))
    let bright=CIImage(color:CIColor(red:1.2,green:0.4,blue:0.2,colorSpace:engine.workingSpace)!).cropped(to:dark.extent)
    let low=pixelData(engine,try engine.features.preview(dark,clipping:true,mask:nil,photo:dark.extent))
    let high=pixelData(engine,try engine.features.preview(bright,clipping:true,mask:nil,photo:bright.extent))
    try check(low[2]>0.9 && low[0]==0 && high[0]>0.9 && high[2]==0,"Clipping indicators do not identify black/white channels.")
    try check(try pixelData(engine,engine.features.preview(image,clipping:false,mask:nil,photo:image.extent))==base,"Disabled preview overlays altered pixels.")
    print("PASS: preview-only clipping indicators and disabled-overlay identity")

    let width=4096,height=32,space=CGColorSpace(name:CGColorSpace.rommrgb)!
    var samples=[UInt16](repeating:65535,count:width*height*4)
    for y in 0..<height { for x in 0..<width {
        let i=(y*width+x)*4;samples[i]=UInt16(20000+x*5);samples[i+1]=10000;samples[i+2]=5000
    }}
    let data=samples.withUnsafeBytes { Data($0) }
    let precision=CIImage(bitmapData:data,bytesPerRow:width*8,size:CGSize(width:width,height:height),format:.RGBA16,colorSpace:space)
    let input=root.appendingPathComponent("precision-source.tif")
    try engine.context.writeTIFFRepresentation(of:precision,to:input,format:.RGBA16,colorSpace:space,options:[:])
    s=neutral;s.negativeLook=1;s.paperLook=1;s.printerCyan=0.12;s.density=0.5;s.rolloff=0.5
    s.colorMask.shape=2;s.colorMask.radiusX=0.8;s.bloom=0.2;s.bloomMask.shape=1
    s.halation=0.2;s.halationMask.shape=2;s.grain=0.08;s.grainShadows=0.3;s.grainHighlights=0.2
    let output=root.appendingPathComponent("all-additions-precision.tif")
    try engine.save(try engine.load(input),input:input,output:output,settings:s,original:"16-bit precision fixture")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    let inputQuality=try FXSourceQuality.inspect(input,requireLightroomTIFF:true)
    try check(quality.width==width && quality.height==height && quality.colorProfile==inputQuality.colorProfile,"New effects changed source size or colour profile.")
    let values=pixelData(engine,try engine.load(output))
    let unique=Set((0..<width).map { Int((values[$0*4]*65535).rounded()) }).count
    try check(unique>1024,"New effects collapsed precision: \(unique) levels.")
    let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try check(recipe.settings==s && recipe.sourceQuality==inputQuality,"New settings/source provenance missing from sidecar.")
    var showcase=FXSettings();showcase.negativeLook=1;showcase.paperLook=1;showcase.density=0.4;showcase.bloom=0.18
    showcase.halation=0.35;showcase.grain=0.2;showcase.grainHighlights=0.3;showcase.frameStyle=11
    showcase.borderScan=scan;showcase.scanUsesAlpha=true;showcase.scanLeft=0.1;showcase.scanRight=0.1;showcase.scanTop=0.2;showcase.scanBottom=80.0/300
    try writeJPEG(engine,try engine.render(FXEngine.demo(),settings:showcase),to:root.appendingPathComponent("additions-preview.jpg"),width:1400,height:1050)
    let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    try encoder.encode(showcase).write(to:root.appendingPathComponent("UI-showcase.json"))
    print("PASS: all new effects preserve full-resolution 16-bit ProPhoto RGB, \(unique) levels and complete recipe")
    print("ALL ADDITION TESTS PASSED")
}
