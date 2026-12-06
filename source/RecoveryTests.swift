import AppKit
import CoreImage

func recoveryTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    func expect(_ condition:Bool,_ message:String) throws { if !condition { throw FXError.message(message) } }
    let engine=try FXEngine()
    func color(_ r:Double,_ g:Double,_ b:Double,_ bias:Double) throws -> [Float] {
        let image=CIImage(color:CIColor(red:r,green:g,blue:b)).cropped(to:CGRect(x:0,y:0,width:2,height:2))
        var settings=FXSettings();settings.skinBias=bias
        return Array(pixelData(engine,try engine.render(image,settings:settings)).prefix(3))
    }
    func luma(_ c:[Float])->Float { c[0]*0.2126+c[1]*0.7152+c[2]*0.0722 }
    func sat(_ c:[Float])->Float { let p=c.map { sqrt(max(0,$0)) }; return (p.max()!-p.min()!)/max(0.0001,p.max()!) }
    for scale:Double in [0.015,0.06,0.3,0.65,1.0,2.0] {
        let base=try color(0.62*scale,0.34*scale,0.22*scale,0)
        let warm=try color(0.62*scale,0.34*scale,0.22*scale,-1)
        let rosy=try color(0.62*scale,0.34*scale,0.22*scale,1)
        try expect(warm.allSatisfy(\.isFinite) && rosy.allSatisfy(\.isFinite),"Non-finite Skin Bias result")
        try expect(luma(warm)<luma(base) && luma(rosy)>luma(base),"Skin Bias brightness direction")
        try expect(sat(warm)>sat(base) && sat(rosy)<sat(base),"Skin Bias saturation direction")
        // Pink-vs-golden shift raises blue relative to green in the positive direction.
        try expect(rosy[2]/rosy[1] > base[2]/base[1] && warm[2]/warm[1] < base[2]/base[1],"Skin Bias hue direction")
    }
    for rgb:[Double] in [[0,0,0],[0.3,0.3,0.3],[0.01,0.01,0.01],[0.1,0.4,0.8],[0.1,0.7,0.2],[2,2,2]] {
        let original=try color(rgb[0],rgb[1],rgb[2],0)
        for b:Double in [-1,1] { try expect(try color(rgb[0],rgb[1],rgb[2],b)==original,"Skin Bias changed protected colour") }
    }
    print("PASS: Skin Bias warmer/deeper/richer and rosier/lighter/softer across six exposure levels; protected neutrals, blues, greens")
    var settings=FXSettings();settings.skinBias=0.7;settings.filmBlend=0
    let demo=CIImage(color:CIColor(red:0.62,green:0.34,blue:0.22)).cropped(to:CGRect(x:0,y:0,width:100,height:66))
    try expect(pixelData(engine,try engine.render(demo,settings:settings))==pixelData(engine,demo),"Color Blend did not bypass Skin Bias")
    settings.filmBlend=1;settings.colorMask.shape=1;settings.colorMask.inverted=true;settings.colorMask.radiusX=1;settings.colorMask.radiusY=1;settings.colorMask.feather=0
    try expect(pixelData(engine,try engine.render(demo,settings:settings))==pixelData(engine,demo),"Color mask did not restrict Skin Bias")
    var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(FXSettings())) as! [String:Any]
    legacy.removeValue(forKey:"skinBias");legacy["version"]=4
    let decoded=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacy))
    try expect(decoded.skinBias==0,"Legacy settings acquired Skin Bias")
    print("PASS: legacy neutrality, Color Blend and local Color mask")
    settings=FXSettings();settings.skinBias = -0.62;settings.density=0.71;settings.rolloff=0.43
    let file=root.appendingPathComponent("draft.json"), store=FXDraftStore(url:file)
    let draft=FXDraft(original:"/originals/John's café.nef",originalUUID:"virtual-uuid",settings:settings)
    try store.flush(draft)
    let relaunched=FXDraftStore(url:file)
    try expect(try relaunched.read(original:draft.original,uuid:draft.originalUUID)?.settings==settings,"Session did not restore exact values")
    do { _=try relaunched.read(original:"/other.nef",uuid:"other-uuid");throw FXError.message("Accepted wrong identity") }
    catch FXError.message(let message) where message != "Accepted wrong identity" {}
    var latest=draft;latest.settings.skinBias=0.28
    store.schedule(draft) { _ in };try store.flush(latest)
    try expect(try relaunched.read(original:draft.original,uuid:draft.originalUUID)?.settings==latest.settings,"Close did not flush latest controls")
    try store.clear();try expect(!FileManager.default.fileExists(atPath:file.path),"Completed draft not cleared")
    print("PASS: atomic drafts survive a new store instance; identity check, latest-value flush, successful cleanup")
    let look=root.appendingPathComponent("look.json");try FXWorkflow.writeSettings(settings,to:look.path)
    let output=root.appendingPathComponent("result.tif")
    let artifact=UUID().uuidString+":1"
    let job=FXJob(input:"",output:output.path,response:root.appendingPathComponent("response").path,original:draft.original,originalUUID:draft.originalUUID,settingsPath:look.path,artifactID:artifact)
    let abandoned=FXOutputLease.temporary(output:output,artifactID:artifact)
    try Data("interrupted render".utf8).write(to:abandoned)
    try expect(try FXWorkflow.checkOutput(job)=="missing","Missing output reconciliation")
    try expect(!FileManager.default.fileExists(atPath:abandoned.path),"Interrupted temporary render not cleaned")
    do {
        let lease=try FXOutputLease(output:output)
        do { _=try FXWorkflow.checkOutput(job);throw FXError.message("Accepted an actively rendering output") }
        catch FXError.message(let message) where message != "Accepted an actively rendering output" {}
        withExtendedLifetime(lease) {}
    }
    print("PASS: output lease blocks concurrent recovery; only this job's interrupted render is removed")
    try engine.save(demo,input:nil,output:output,settings:settings,original:draft.original,originalUUID:draft.originalUUID,artifactID:artifact)
    try expect(try FXWorkflow.checkOutput(job)=="ready","Committed TIFF reconciliation")
    let bytes=try Data(contentsOf:output)
    var foreign=job;foreign.artifactID=UUID().uuidString
    do { _=try FXWorkflow.checkOutput(foreign);throw FXError.message("Accepted unrelated output") }
    catch FXError.message(let message) where message != "Accepted unrelated output" {}
    try expect(try Data(contentsOf:output)==bytes,"Unrelated collision changed the TIFF")
    try FileManager.default.removeItem(at:output)
    try expect(try FXWorkflow.checkOutput(job)=="missing","Owned orphan recipe did not recover")
    try expect(!FileManager.default.fileExists(atPath:output.path+".dunkelkammer.json"),"Owned orphan recipe remains")
    print("PASS: commit-before-checkpoint recovery, unrelated output protection, owned orphan-sidecar rollback")
    let state=FXWorkflowState(version:1,id:UUID().uuidString,kind:"batch",catalog:"/test/catalog.lrcat",created:"2026-10-01",phase:"paused",items:[.init(source:"/raw.nef",uuid:"uuid",output:"/result.tif",status:"pending")])
    let incoming=root.appendingPathComponent("next.json"),manifest=root.appendingPathComponent("manifest.json")
    try JSONEncoder().encode(state).write(to:incoming)
    let commit=FXJob(input:incoming.path,output:manifest.path,response:"",original:"")
    try FXWorkflow.commit(commit)
    let good=try Data(contentsOf:manifest)
    try Data("{broken".utf8).write(to:incoming)
    do { try FXWorkflow.commit(commit);throw FXError.message("Accepted broken checkpoint") }
    catch FXError.message(let message) where message == "Accepted broken checkpoint" { throw FXError.message(message) }
    catch {}
    try expect(try Data(contentsOf:manifest)==good,"Failed checkpoint destroyed last complete state")
    print("PASS: invalid checkpoint leaves the last valid workflow intact")
    print("ALL RECOVERY AND SKIN BIAS TESTS PASSED")
}
