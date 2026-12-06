import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

func workflowTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(), source=engine.previewSource(FXEngine.demo(),edge:180)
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
    CGImageDestinationAddImage(dest,cg,nil);guard CGImageDestinationFinalize(dest) else { throw FXError.message("Could not save scan fixture.") }
    for style in 0...11 {
        var s=FXSettings();s.frameStyle=style
        if style==11 {
            s.borderScan=try FXBorderScan.read(scanURL)
            s.scanUsesAlpha=true
        }
        for rotation in (style==11 ? Array(0...3):[0]) {
            s.scanRotation=rotation
            let neutral=try engine.render(source,settings:s), before=try engine.frame(source,settings:s)
            guard neutral.extent==before.extent, pixelData(engine,neutral)==pixelData(engine,before) else {
                throw FXError.message("Comparison misalignment at frame \(style), rotation \(rotation).")
            }
            s.density=0.8;s.exposure=0.3;s.bloom=0.3;s.halation=0.3
            let edited=try engine.render(source,settings:s)
            guard edited.extent==before.extent else { throw FXError.message("Comparison canvas dimensions differ.") }
            s.density=0;s.exposure=0;s.bloom=0;s.halation=0
        }
    }
    print("PASS: registered before/after for all 12 frame styles and four scan rotations")
    let path=root.appendingPathComponent("look.json").path
    var s=FXSettings();s.density=0.61;s.rolloff=0.32;s.frameStyle=7
    try FXWorkflow.writeSettings(s,to:path)
    guard try FXWorkflow.settings(at:path)==s else { throw FXError.message("Settings did not round trip.") }
    let recipe=root.appendingPathComponent("result.tif.dunkelkammer.json")
    let encoder=JSONEncoder()
    try encoder.encode(FXRecipe(original:"/originals/John's café.nef",settings:s,originalUUID:"virtual-copy-uuid")).write(to:recipe)
    let response=root.appendingPathComponent("inspect.txt").path
    let job=FXJob(input:recipe.path,output:root.appendingPathComponent("restored.json").path,response:response,original:"")
    try FXWorkflow.inspect(job)
    guard try FXWorkflow.settings(at:job.output)==s,
          try String(contentsOfFile:response+".original",encoding:.utf8)=="/originals/John's café.nef",
          try String(contentsOfFile:response+".uuid",encoding:.utf8)=="virtual-copy-uuid" else { throw FXError.message("Original identity or settings lost.") }
    print("PASS: re-edit protocol retains exact settings, Unicode path and virtual-copy identity")
    var legacy=FXRecipe(original:"/old/source.nef",settings:s);legacy.application="PrismFX"
    try encoder.encode(legacy).write(to:recipe);try FXWorkflow.inspect(job)
    guard try String(contentsOfFile:response+".uuid",encoding:.utf8)=="" else { throw FXError.message("Legacy UUID handling failed.") }
    legacy.original="not a path";try encoder.encode(legacy).write(to:recipe)
    do { try FXWorkflow.inspect(job);throw FXError.message("Accepted invalid source") }
    catch FXError.message(let m) where m != "Accepted invalid source" {}
    print("PASS: legacy recipes load and invalid originals are rejected")
    print("ALL WORKFLOW TESTS PASSED")
}

/// Full TIFF round trip on a previously graded and framed photo. A finish must
/// only apply the requested new settings to that rendered base.
func finishTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    func expect(_ condition:Bool,_ message:String) throws { if !condition { throw FXError.message(message) } }
    let engine=try FXEngine(), encoder=JSONEncoder(), decoder=JSONDecoder()
    let source=engine.previewSource(FXEngine.demo(),edge:320)
    var graded=FXSettings();graded.density=0.7;graded.exposure = -0.3;graded.temperature=0.3;graded.frameStyle=7
    let base=root.appendingPathComponent("Already edited.tif")
    try engine.save(source,input:nil,output:base,settings:graded,original:"/raw/source.nef",originalUUID:"raw-uuid")
    let baseBytes=try Data(contentsOf:base), baseRecipe=try Data(contentsOf:URL(fileURLWithPath:base.path+".dunkelkammer.json"))
    let loaded=try engine.load(base)
    try expect(pixelData(engine,try engine.render(loaded,settings:FXSettings()))==pixelData(engine,loaded),"Neutral finish changed the graded base")
    var finish=FXSettings();finish.bloom=0.32;finish.halation=0.4
    let look=root.appendingPathComponent("finish.json"), output=root.appendingPathComponent("Finished.tif")
    try FXWorkflow.writeSettings(finish,to:look.path)
    let job=FXJob(input:base.path,output:output.path,response:root.appendingPathComponent("reply").path,original:base.path,originalUUID:"edited-uuid",settingsPath:look.path,artifactID:"finish-test:1",sourceMode:.finish)
    try FXWorkflow.render(job)
    try expect(try FXWorkflow.checkOutput(job)=="ready","Finish output not recoverable")
    let recipe=try decoder.decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.sourceMode == .finish && recipe.original == base.path && recipe.originalUUID == "edited-uuid" && recipe.settings == finish,"Finish provenance or settings lost")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true), originalQuality=try FXSourceQuality.inspect(base)
    try expect(quality.width==originalQuality.width && quality.height==originalQuality.height && quality.bitsPerComponent==16 && quality.colorProfile==originalQuality.colorProfile,"Finish changed dimensions/profile/depth")
    let rendered=try engine.load(output)
    try expect(pixelData(engine,rendered) != pixelData(engine,loaded),"Bloom and halation had no effect")
    try expect(try Data(contentsOf:base)==baseBytes && Data(contentsOf:URL(fileURLWithPath:base.path+".dunkelkammer.json"))==baseRecipe,"Finishing modified its base or earlier recipe")
    print("PASS: neutral finish is pixel-identical; bloom/halation render over a graded/framed TIFF at the same dimensions, profile and 16-bit depth; base untouched")
    let inspect=FXJob(input:output.path+".dunkelkammer.json",output:root.appendingPathComponent("restored.json").path,response:job.response,original:"")
    try FXWorkflow.inspect(inspect)
    try expect(try String(contentsOfFile:job.response+".source-mode",encoding:.utf8)=="finish" && String(contentsOfFile:job.response+".original",encoding:.utf8)==base.path,"Re-edit did not select the finish base")
    try expect(try FXWorkflow.settings(at:inspect.output)==finish,"Re-edit loaded more than the finishing pass")
    var wrongMode=job;wrongMode.sourceMode=nil
    do { _=try FXWorkflow.checkOutput(wrongMode);throw FXError.message("Accepted wrong mode") }
    catch FXError.message(let m) where m != "Accepted wrong mode" {}
    print("PASS: finish re-edit restores its base and only its own effects; output reconciliation rejects a different source mode")
    let state=FXWorkflowState(version:1,id:UUID().uuidString,kind:"finish",catalog:"/test/catalog.lrcat",created:"2026-10-03",phase:"paused",items:[.init(source:base.path,uuid:"edited-uuid",output:output.path,status:"pending",sourceMode:.finish)])
    let incoming=root.appendingPathComponent("state.json"), manifest=root.appendingPathComponent("manifest.json")
    try encoder.encode(state).write(to:incoming)
    try FXWorkflow.commit(FXJob(input:incoming.path,output:manifest.path,response:"",original:""))
    let restored=try decoder.decode(FXWorkflowState.self,from:Data(contentsOf:manifest))
    try expect(restored.kind=="finish" && restored.items[0].sourceMode == .finish,"Resume lost finishing mode")
    var invalid=state;invalid.items[0].sourceMode=nil
    do { try invalid.validate();throw FXError.message("Accepted ambiguous finishing base") }
    catch FXError.message(let m) where m != "Accepted ambiguous finishing base" {}
    let old=FXRecipe(original:"/raw/old.nef",settings:finish)
    try encoder.encode(old).write(to:incoming)
    try FXWorkflow.inspect(FXJob(input:incoming.path,output:inspect.output,response:job.response,original:""))
    try expect(try String(contentsOfFile:job.response+".source-mode",encoding:.utf8)=="original","Legacy recipe source mode changed")
    var unknown=try JSONSerialization.jsonObject(with:encoder.encode(recipe)) as! [String:Any];unknown["sourceMode"]="future"
    let bad=try JSONSerialization.data(withJSONObject:unknown)
    do { _=try decoder.decode(FXRecipe.self,from:bad);throw FXError.message("Accepted unknown mode") }
    catch FXError.message(let m) where m == "Accepted unknown mode" { throw FXError.message(m) }
    catch {}
    print("PASS: finish queue mode persists; ambiguous/unknown modes rejected; earlier recipes retain original-source behaviour")
    print("ALL FINISH TESTS PASSED")
}
