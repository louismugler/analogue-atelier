import AppKit
import CoreImage
import ImageIO

func opticsTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine()
    func expect(_ condition:Bool,_ message:String) throws { if !condition { throw FXError.message(message) } }
    func pixels(_ image:CIImage,_ s:FXSettings,identity:String="") throws -> [Float] { pixelData(engine,try engine.render(image,settings:s,identity:identity)) }
    let scene=engine.previewSource(FXEngine.demo(),edge:384),base=pixelData(engine,scene)
    try expect(base.contains(where:{$0>0.05}),"Graphics services returned an empty image")
    var s=FXSettings();try expect(try pixels(scene,s)==base,"New defaults changed the image")
    var old=try JSONSerialization.jsonObject(with:JSONEncoder().encode(s)) as! [String:Any]
    for key in ["optics","wear","linkedLight"] {old.removeValue(forKey:key)};old["version"]=5
    let legacy=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:old))
    try expect(try pixels(scene,legacy)==base,"v5 look gained new effects")
    print("PASS: neutral defaults and old recipes preserve pixels")
    for mode in 1...4 {
        s=FXSettings();s.optics.mode=mode;s.optics.amount=0.85;s.optics.radius=0.035
        let values=try pixels(scene,s)
        try expect(values.allSatisfy(\.isFinite),"Non-finite lens pixels")
        try expect(zip(values,base).contains(where:{abs($0-$1)>0.001}),"Lens mode has no effect")
        let center=(Int(scene.extent.height)/2*Int(scene.extent.width)+Int(scene.extent.width)/2)*4
        try expect(Array(values[center..<center+4])==Array(base[center..<center+4]),"Lens mode altered protected centre")
        try expect(stride(from:3,to:values.count,by:4).allSatisfy({abs(values[$0]-1)<0.00001}),"Transparent lens edges")
        try writeJPEG(engine,try engine.render(FXEngine.demo(),settings:s),to:root.appendingPathComponent("lens-mode-\(mode).jpg"),width:1200,height:800)
    }
    let b=CGRect(x:0,y:0,width:320,height:240)
    let flat=CIImage(color:CIColor(red:0.3,green:0.3,blue:0.3,colorSpace:engine.workingSpace)!).cropped(to:b)
    for mode in 1...4 {
        s=FXSettings();s.optics.mode=mode;s.optics.amount=1;s.optics.focus=0;s.optics.radius=0.045;s.optics.highlights=1
        let values=try pixels(flat,s)
        try expect(stride(from:0,to:values.count,by:4).allSatisfy({abs(values[$0]-0.3)<0.0005}),"Blur changed flat-field brightness or edges: mode \(mode), range \(stride(from:0,to:values.count,by:4).map { values[$0] }.min()!)...\(stride(from:0,to:values.count,by:4).map { values[$0] }.max()!)")
    }
    print("PASS: all four lens modes, protected focus, opacity and flat-field energy")
    let dark=CIImage(color:CIColor(red:0.003,green:0.003,blue:0.003,colorSpace:engine.workingSpace)!).cropped(to:b)
    var points=dark
    for y in [60,120,180] { for x in [60,160,260] {
        points=CIImage(color:CIColor(red:3,green:1.5,blue:0.4,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:x-2,y:y-2,width:4,height:4)).composited(over:points)
    }}
    var aperturePixels=[[Float]]()
    for shape in 0...4 {
        s=FXSettings();s.optics.mode=4;s.optics.amount=1;s.optics.focus=0;s.optics.radius=0.045;s.optics.shape=shape
        let output=try engine.render(points,settings:s);aperturePixels.append(pixelData(engine,output))
        try writeJPEG(engine,output,to:root.appendingPathComponent("bokeh-\(shape).jpg"),width:960,height:720)
    }
    for a in 0...4 { for b in 0...4 where a != b {
        try expect(zip(aperturePixels[a],aperturePixels[b]).contains(where:{abs($0-$1)>0.005}),"Aperture shapes are indistinguishable")
    }}
    let mid=(120*320+160)*4
    try expect(aperturePixels[0][mid]>aperturePixels[4][mid]+0.03,"Ring bokeh has no hollow centre")
    s.optics.shape=3;s.optics.swirl=0.85;s.optics.highlights=0.4;s.optics.anamorphic=1.4
    try expect(try pixels(points,s) != aperturePixels[3],"Swirl and stretch have no effect")
    s=FXSettings();s.optics.aberration=0.8
    try expect(try pixels(scene,s) != base,"Colour fringe has no effect")
    try expect(try pixels(flat,s)==pixelData(engine,flat),"Colour fringe altered uniform colour")
    print("PASS: five distinct aperture shapes, ring centre, swirl/stretch and colour fringe")
    for distribution in 0...2 { for tone in 0...2 {
        s=FXSettings();s.wear.amount=0.8;s.wear.size=3;s.wear.distribution=distribution;s.wear.tone=tone
        let values=try pixels(flat,s)
        try expect(values.allSatisfy(\.isFinite) && zip(values,pixelData(engine,flat)).contains(where:{abs($0-$1)>0.01}),"Invisible or invalid wear")
        try expect(try values==pixels(flat,s),"Wear not deterministic")
    }}
    s.wear.perImage=true
    let first=try pixels(flat,s,identity:"virtual-A"),second=try pixels(flat,s,identity:"virtual-B")
    try expect(first != second,"Per-image patterns are identical")
    try expect(try first==pixels(flat,s,identity:"virtual-A"),"Identity did not reproduce pattern")
    s.wear.perImage=false
    try expect(try pixels(flat,s,identity:"A")==pixels(flat,s,identity:"B"),"Shared pattern depends on source")
    let originalPattern=try pixels(flat,s);s.wear.seed+=1
    try expect(try pixels(flat,s) != originalPattern,"New seed did not change the pattern")
    s.wear.dust=0;s.wear.scratches=0
    try expect(try pixels(flat,s)==pixelData(engine,flat),"Zero-density wear changed pixels")
    print("PASS: wear distribution/tone, zero density, fixed seed and repeatable per-virtual-copy patterns")
    // A top-right source tests Core Image's bottom-origin versus editor top-origin.
    let bright=CIImage(color:CIColor(red:2,green:2,blue:2,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:232,y:172,width:16,height:16)).composited(over:dark)
    s=FXSettings();s.linkedLight.enabled=true;s.linkedLight.x=0.72;s.linkedLight.y=0.28;s.linkedLight.search=0.12
    let resolved=try engine.optical.resolveLight(bright,settings:s,engine:engine)
    try expect(abs(resolved.x-0.75)<0.015 && abs(resolved.y-0.25)<0.015,"Linked light selected incorrect coordinates: \(resolved.x),\(resolved.y)")
    try expect(resolved.intensity>0.5,"Bright source has no flare")
    try expect(try engine.optical.resolveLight(dark,settings:s,engine:engine).intensity==0,"Dark source generated flare")
    let dim=bright.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:-1.0])
    try expect(try engine.optical.resolveLight(dim,settings:s,engine:engine).intensity<resolved.intensity,"Linked flare ignores source brightness")
    s.linkedLight.direction=35;s.linkedLight.offsetX = -0.1
    let offset=try engine.optical.resolveLight(bright,settings:s,engine:engine)
    try expect(abs(offset.x-(resolved.x-0.1))<0.001 && abs(offset.rotation-resolved.rotation)>10,"Linked light trims ignored")
    try expect(try pixels(bright,s)==pixels(bright,s),"Linked flare not reproducible")
    print("PASS: top-origin light picking, brightness response, dark-source suppression and manual trims")
    s.optics.mode=4;s.optics.amount=0.35;s.optics.shape=2;s.optics.swirl=0.3;s.optics.aberration=0.2
    s.wear.amount=0.4;s.wear.perImage=true
    let input=root.appendingPathComponent("source.tif"),output=root.appendingPathComponent("optical-result.tif")
    let space=CGColorSpace(name:CGColorSpace.rommrgb)!
    try engine.context.writeTIFFRepresentation(of:bright,to:input,format:.RGBA16,colorSpace:space,options:[:])
    try engine.save(engine.load(input),input:input,output:output,settings:s,original:"/test/source.nef",originalUUID:"virtual-A")
    let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.settings==s && recipe.originalUUID=="virtual-A","New controls or identity missing in recipe")
    let q=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    try expect(q.width==320 && q.height==240 && q.bitsPerComponent==16 && q.colorProfile == (try FXSourceQuality.inspect(input,requireLightroomTIFF:true)).colorProfile,"Optics lost full-size TIFF quality")
    let again=root.appendingPathComponent("reedit-result.tif")
    try engine.save(engine.load(input),input:input,output:again,settings:recipe.settings,original:recipe.original,originalUUID:recipe.originalUUID)
    try expect(pixelData(engine,try engine.load(output))==pixelData(engine,try engine.load(again)),"Re-edit changed the rendered result")
    let store=FXDraftStore(url:root.appendingPathComponent("draft.json"));try store.flush(FXDraft(original:"/test/source.nef",originalUUID:"virtual-A",settings:s))
    try expect(try store.read(original:"/test/source.nef",uuid:"virtual-A")?.settings==s,"Recovery lost optics controls")
    var invalid=s;invalid.optics.radius=Double.nan
    do {_=try invalid.validated();throw FXError.message("Accepted invalid optics")}
    catch FXError.message(let message) where message != "Accepted invalid optics" {}
    let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    var showcase=FXSettings();showcase.optics.mode=4;showcase.optics.amount=0.6;showcase.optics.shape=3;showcase.optics.radius=0.026;showcase.optics.swirl=0.65
    showcase.optics.aberration=0.3;showcase.wear.amount=0.55;showcase.wear.dust=0.4;showcase.wear.size=1.5;showcase.wear.tone=2;showcase.wear.perImage=true
    showcase.density=0.45;showcase.rolloff=0.45;showcase.frameStyle=7
    try encoder.encode(showcase).write(to:root.appendingPathComponent("UI-showcase.json"))
    try writeJPEG(engine,try engine.render(FXEngine.demo(),settings:showcase,identity:"demo"),to:root.appendingPathComponent("optical-showcase.jpg"),width:1200,height:900)
    print("PASS: 16-bit ProPhoto export, exact re-edit pixels, draft recovery and settings validation")
    print("ALL OPTICS, LIGHT SOURCE AND WEAR TESTS PASSED")
}
