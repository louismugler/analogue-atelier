import AppKit
import CoreImage
import ImageIO

func creativeTests(_ root:URL)throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(),encoder=JSONEncoder(),decoder=JSONDecoder()
    encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    func expect(_ ok:Bool,_ message:String)throws {if !ok {throw FXError.message(message)}}
    func pixels(_ image:CIImage,_ s:FXSettings)throws->[Float] {pixelData(engine,try engine.render(image,settings:s))}
    let bounds=CGRect(x:0,y:0,width:320,height:240),black=CIImage(color:.black).cropped(to:bounds)
    let flat=CIImage(color:CIColor(red:0.2,green:0.3,blue:0.4,colorSpace:engine.workingSpace)!).cropped(to:bounds)
    let point=CIImage(color:.white).cropped(to:CGRect(x:157,y:117,width:6,height:6)).composited(over:black)
    let base=pixelData(engine,point)
    var old=try JSONSerialization.jsonObject(with:encoder.encode(FXSettings())) as! [String:Any]
    old["version"]=9
    for k in ["snapshots","flareLayers","primaryFlareName","primaryFlareEnabled","flareMask"] {old.removeValue(forKey:k)}
    var motion=old["motion"] as! [String:Any];motion.removeValue(forKey:"path");old["motion"]=motion
    let legacy=try decoder.decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:old))
    try expect(try pixels(point,legacy)==base,"Old settings are not neutral")
    var s=FXSettings();s.motion.mode=4;s.motion.amount=1;s.motion.length=0.25
    var unique=[[Float]]()
    for path in [FXShutterPath.line,FXShutterPath.preset(0),FXShutterPath.preset(1),FXShutterPath.preset(2)] {
        s.motion.path=path
        let result=try engine.render(point,settings:s),p=pixelData(engine,result)
        try expect(p != base && p.allSatisfy(\.isFinite) && result.extent==bounds,"Custom path is invalid or inactive")
        try expect(stride(from:3,to:p.count,by:4).allSatisfy{p[$0]==1},"Custom path has transparent edges")
        try expect(try p==pixels(point,s),"Custom path changes on repeat")
        try expect(!unique.contains(p),"Different custom paths render identically");unique.append(p)
        let constant=try pixels(flat,s),original=pixelData(engine,flat)
        try expect(zip(constant,original).allSatisfy{abs($0-$1)<0.001},"Custom path changes flat-field exposure")
    }
    let orientationProbe=pixelData(engine,CIImage(color:.white).cropped(to:CGRect(x:150,y:210,width:8,height:8)).composited(over:black))
    // toBitmap row ordering is independent of Core Image's bottom-origin coordinates.
    let rowsIncreaseUp=(stride(from:0,to:orientationProbe.count,by:4).first(where:{orientationProbe[$0]>0.9}) ?? 0)/4/320>120
    func centroid(_ p:[Float])->(Double,Double) {
        var weight=0.0,xsum=0.0,ysum=0.0
        for y in 0..<240 {for x in 0..<320 {let w=Double(p[(y*320+x)*4]);weight+=w;xsum+=Double(x)*w;ysum+=Double(y)*w}}
        return (xsum/weight,rowsIncreaseUp ? ysum/weight:239-ysum/weight)
    }
    s.motion.path=FXShutterPath.line;s.motion.balance = -1
    let right=try pixels(point,s);try expect(centroid(right).0>180,"Drawn trail does not follow left-to-right path")
    s.motion.path=s.motion.path.reversed()
    try expect(try centroid(pixels(point,s)).0<140,"Reverse path does not reverse trail")
    s.motion.path=[.init(x:0.5,y:0.1),.init(x:0.5,y:0.9)]
    try expect(try centroid(pixels(point,s)).1<100,"Top-origin path moves in the wrong direction")
    s.motion.angle=90
    try expect(try centroid(pixels(point,s)).0>180,"Path rotation not applied")
    s.motion.path=FXShutterPath.line;s.motion.angle=0;s.motion.balance=0
    let two=try pixels(point,s)
    s.motion.path=[.init(x:0.15,y:0.5),.init(x:0.16,y:0.5),.init(x:0.17,y:0.5),.init(x:0.85,y:0.5)]
    try expect(try two==pixels(point,s),"Uneven mouse spacing changes the exposure")
    s.motion.amount=0;try expect(try pixels(point,s)==base,"Zero custom blend changes pixels")
    s.motion.amount=1;s.motion.length=0;try expect(try pixels(point,s)==base,"Zero custom length changes pixels")
    s.motion.length=0.25;s.motion.protection=1;s.optics.x=0.5;s.optics.y=0.5;s.optics.focus=0.3
    try expect(try pixels(point,s)==base,"Custom path does not protect focus area")
    print("PASS: legacy neutrality, four distinct drawn paths, repeatability, exposure, opacity, direction/reversal/rotation, event-spacing independence and focus protection")

    var a=FXSettings.preset(5);a.bloom=0;a.x=0.2;a.y=0.3;a.intensity=0.25
    var b=FXSettings.preset(12);b.bloom=0;b.x=0.8;b.y=0.6;b.intensity=0.3
    let first=try pixels(flat,a),second=try pixels(flat,b)
    s=FXSettings();s.flareLayers=[FXFlareLayer(name:"Second",controls:FXFlareControls(b))]
    try expect(try pixels(flat,s)==second,"One additional flare differs from primary renderer")
    s=a;s.flareLayers=[FXFlareLayer(name:"Second",controls:FXFlareControls(b))]
    let both=try pixels(flat,s)
    try expect(both != first && both != second,"Multiple flares are not combined")
    s.flareLayers[0].enabled=false
    try expect(try pixels(flat,s)==first,"Hiding an extra layer does not restore primary")
    s.flareLayers[0].enabled=true;s.primaryFlareEnabled=false
    try expect(try pixels(flat,s)==second,"Hiding primary does not retain extra layer")
    s.primaryFlareEnabled=true;s.flareLayers[0].controls.mask.shape=1;s.flareLayers[0].controls.mask.radiusX=0.1;s.flareLayers[0].controls.mask.radiusY=0.1
    let masked=try pixels(flat,s)
    try expect(masked != both,"Additional flare mask ignored")
    try expect(Array(masked.prefix(4))==Array(first.prefix(4)),"Flare mask changed pixels outside mask")
    s.flareLayers[0].controls.linkedLight.enabled=true
    try expect(try pixels(black,s)==pixels(black,a),"Dark linked source did not suppress its layer")
    var sample=s;s.primaryFlareEnabled=true;s.flareLayers[0].controls.linkedLight.enabled=false
    try expect(pixelData(engine,try engine.flareSample(bounds:bounds,settings:sample))==pixelData(engine,try engine.flareSample(bounds:bounds,settings:a)),"Selected flare sample leaks other layers")
    s=a;s.primaryFlareEnabled=false
    try expect(try pixels(flat,s)==pixelData(engine,flat),"Hidden primary is not neutral")
    s=a
    for i in 0..<7 {var p=b;p.x=Double(i+1)/8;s.flareLayers.append(FXFlareLayer(name:"Light \(i)",controls:FXFlareControls(p)))}
    try expect(try pixels(flat,s).allSatisfy(\.isFinite),"Eight-layer stack failed")
    print("PASS: shared flare renderer, independent layers, visibility, masks, linked-source suppression, selected preview isolation and eight-light stack")

    s=a;s.motion.mode=4;s.motion.amount=0.8;s.motion.length=0.12;s.motion.path=FXShutterPath.preset(1)
    s.flareLayers=[FXFlareLayer(name:"Cool light",controls:FXFlareControls(b))]
    s.snapshots=[FXLookSnapshot(name:"Warm / Cool",settings:s)]
    let originalLook=s.withoutSnapshots
    s.density=0.55;s.motion.path=FXShutterPath.preset(2);s.frameStyle=7
    s.snapshots.append(FXLookSnapshot(name:"Loop + Frame",settings:s))
    try expect(s.snapshots.allSatisfy{$0.settings.snapshots.isEmpty},"Snapshots became recursively nested")
    let restored=s.restoring(s.snapshots[0])
    try expect(restored.withoutSnapshots==originalLook && restored.snapshots==s.snapshots,"Restoring loses look or other snapshots")
    try expect(try pixels(point,s)==pixels(point,s.withoutSnapshots),"Snapshot library changes rendered pixels")
    try expect(s.replacingEffects(with:FXSettings()).snapshots==s.snapshots,"Reset lost snapshots")
    try expect(try s.loadingPreset(FXSettings()).snapshots==s.snapshots,"Loading a preset discarded existing snapshots")
    try expect(try FXSettings().loadingPreset(s).snapshots==s.snapshots,"Preset snapshot import failed")
    try expect(try s.loadingPreset(s).snapshots==s.snapshots,"Loading preset duplicated snapshots")
    let encoded=try encoder.encode(s)
    try expect(try decoder.decode(FXSettings.self,from:encoded).validated()==s,"Creative settings failed Codable round trip")
    try encoded.write(to:root.appendingPathComponent("combined-settings.json"))
    for kind in 0..<8 {
        var bad=s
        switch kind {
        case 0:bad.version=9
        case 1:bad.motion.path=[.init(x:0.5,y:0.5),.init(x:0.5,y:0.5)]
        case 2:bad.motion.path[0].x = .nan
        case 3:bad.flareLayers[0].controls.intensity = .infinity
        case 4:bad.flareLayers.append(bad.flareLayers[0])
        case 5:bad.snapshots[0].settings.snapshots=[bad.snapshots[1]]
        case 6:bad.snapshots.append(bad.snapshots[0])
        default:bad.snapshots[0].name=String(repeating:"x",count:49)
        }
        do {_=try bad.validated();throw FXError.message("Invalid case \(kind) accepted")}
        catch let e as FXError {if e.localizedDescription.contains("accepted") {throw e}}
    }
    print("PASS: independent snapshots, exact restore, neutral library, reset retention, serialization and invalid-state rejection")

    let full=engine.previewSource(FXEngine.demo(),edge:1800)
    let input=root.appendingPathComponent("source.tif"),output=root.appendingPathComponent("result.tif")
    try engine.context.writeTIFFRepresentation(of:full,to:input,format:.RGBA16,colorSpace:CGColorSpace(name:CGColorSpace.rommrgb)!,options:[:])
    let bytes=try Data(contentsOf:input)
    try engine.save(engine.load(input),input:input,output:output,settings:s,original:input.path,originalUUID:"creative-fixture",sourceMode:.finish)
    let recipe=try decoder.decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.settings==s,"Saved TIFF recipe lost creative tools")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true),sourceQuality=try FXSourceQuality.inspect(input,requireLightroomTIFF:true)
    let layout=FXEngine.frameLayout(bounds:full.extent,settings:s)
    try expect(quality.bitsPerComponent==16 && quality.width==Int(layout.canvas.width) && quality.height==Int(layout.canvas.height) && quality.colorProfile==sourceQuality.colorProfile,"Full-resolution/profile export failed")
    let again=root.appendingPathComponent("reedit.tif")
    try engine.save(engine.load(input),input:input,output:again,settings:recipe.settings,original:input.path,originalUUID:"creative-fixture",sourceMode:.finish)
    try expect(pixelData(engine,try engine.load(output))==pixelData(engine,try engine.load(again)),"Creative re-edit changed pixels")
    try expect(try Data(contentsOf:input)==bytes,"Source was changed")
    try FXWorkflow.writeSettings(s,to:root.appendingPathComponent("batch.json").path)
    try expect(try FXWorkflow.settings(at:root.appendingPathComponent("batch.json").path)==s,"Batch settings lost creative tools")
    let store=FXDraftStore(url:root.appendingPathComponent("draft.json"))
    try store.flush(FXDraft(original:input.path,originalUUID:"creative-fixture",settings:s))
    try expect(try store.read(original:input.path,uuid:"creative-fixture")?.settings==s,"Recovery lost creative tools")
    try writeJPEG(engine,try engine.load(output),to:root.appendingPathComponent("combined.jpg"),width:1000,height:750)
    for (i,path) in [FXShutterPath.line,FXShutterPath.preset(0),FXShutterPath.preset(1),FXShutterPath.preset(2)].enumerated() {
        var p=FXSettings();p.motion.mode=4;p.motion.amount=1;p.motion.length=0.25;p.motion.path=path
        try writeJPEG(engine,try engine.render(point,settings:p),to:root.appendingPathComponent("path-\(i).jpg"),width:640,height:480)
    }
    let high=engine.previewSource(full,edge:800),low=engine.previewSource(high,edge:400)
    var check=s.withoutSnapshots;check.frameStyle=0
    let highPixels=pixelData(engine,engine.previewSource(try engine.render(high,settings:check),edge:400)),lowPixels=try pixels(low,check)
    let error=zip(highPixels,lowPixels).reduce(Float(0)){$0+abs($1.0-$1.1)}/Float(highPixels.count)
    try expect(error<0.015,"Preview/full-size inconsistency: \(error)")
    print("PASS: full-size 16-bit/profile TIFF, exact re-edit, original retention, batch, recovery and preview consistency (mean error \(error))")
    print("ALL SNAPSHOT, DRAWN SHUTTER AND FLARE LAYER TESTS PASSED")
}
