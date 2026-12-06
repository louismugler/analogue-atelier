import AppKit
import CoreImage

func flareTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(),encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    func expect(_ condition:Bool,_ message:String) throws { if !condition { throw FXError.message(message) } }
    let bounds=CGRect(x:0,y:0,width:360,height:220)
    let black=CIImage(color:.black).cropped(to:bounds)
    var results=[[Float]]()
    for style in FXFlareCatalog.styles {
        var s=FXFlareCatalog.reference(FXSettings.preset(style.id));s.size=0.8
        let layer=try engine.flareSample(bounds:bounds,settings:s),pixels=pixelData(engine,layer)
        try expect(pixels.allSatisfy(\.isFinite),"Invalid pixels for \(style.name)")
        try expect(stride(from:0,to:pixels.count,by:4).contains(where:{pixels[$0]>0.03}),"Invisible \(style.name)")
        try expect(stride(from:3,to:pixels.count,by:4).allSatisfy({pixels[$0]==1}),"Opacity error for \(style.name)")
        try expect(pixels==pixelData(engine,try engine.render(black,settings:s)),"Preview and compositing differ for \(style.name)")
        try expect(pixels==pixelData(engine,try engine.flareSample(bounds:bounds,settings:s)),"Non-repeatable \(style.name)")
        results.append(pixels)
        try writeJPEG(engine,try engine.flareSample(bounds:CGRect(x:0,y:0,width:1080,height:660),settings:s),
                      to:root.appendingPathComponent("flare-\(style.id).jpg"),width:1080,height:660)
        try encoder.encode(s).write(to:root.appendingPathComponent("style-\(style.id).json"))
        for (x,y,size,angle):(Double,Double,Double,Double) in [(0,0,0.2,-180),(1,1,2,180),(0.5,0.5,1,0)] {
            s.x=x;s.y=y;s.size=size;s.rotation=angle;s.intensity=2
            let values=pixelData(engine,try engine.flareSample(bounds:CGRect(x:0,y:0,width:95,height:160),settings:s))
            try expect(values.allSatisfy(\.isFinite),"Invalid edge/portrait flare: \(style.name)")
        }
        s.intensity=0
        try expect(pixelData(engine,try engine.flareSample(bounds:bounds,settings:s))==pixelData(engine,black),"Zero intensity is not black")
    }
    for a in results.indices { for b in results.indices where a<b {
        let difference=zip(results[a],results[b]).reduce(Float(0)){$0+abs($1.0-$1.1)}/Float(results[a].count)
        try expect(difference>0.0001,"Indistinguishable flare styles \(a)/\(b)")
    }}
    print("PASS: all 13 distinct flares, portrait/edge positions, finite pixels, opacity, repeatability and exact black-preview/compositor match")
    for id in [5,6,7,8,9,10,11,12] {
        var s=FXFlareCatalog.reference(FXSettings.preset(id))
        let base=pixelData(engine,try engine.flareSample(bounds:bounds,settings:s))
        s.rotation=39
        try expect(base != pixelData(engine,try engine.flareSample(bounds:bounds,settings:s)),"Rotation has no effect for \(id)")
        if FXFlareCatalog.hasRays(id) { s.rayAmount=0 }
        else if FXFlareCatalog.hasRing(id) { s.ringWidth=0.12 }
        else { s.ghosts=0;s.size=1.3 }
        try expect(base != pixelData(engine,try engine.flareSample(bounds:bounds,settings:s)),"Detail control has no effect")
    }
    var rich=FXSettings.preset(7);rich.density=0.8;rich.bloom=0.4;rich.grain=0.7;rich.wear.amount=0.5;rich.frameStyle=7
    rich.prism=FXPrismSettings.preset(3)
    rich.linkedLight.enabled=true;rich.intensity=0
    let reference=FXFlareCatalog.reference(rich),isolated=FXFlareCatalog.isolated(rich)
    try expect(reference.intensity==0.8 && !reference.linkedLight.enabled && reference.x==0.24,"Reference sample is not independent of intensity/source")
    try expect(isolated.density==0 && isolated.bloom==0 && isolated.grain==0 && isolated.wear.amount==0 && isolated.frameStyle==0 && isolated.prism==FXPrismSettings(),"Photographic effects leaked into preview")
    let resolved=try engine.optical.resolveLight(black,settings:isolated,engine:engine)
    try expect(resolved.intensity==0,"Current sample invents a flare on a dark source")
    print("PASS: style samples work with disabled/dark flares; current sample honours linked light; unrelated effects excluded")
    let input=root.appendingPathComponent("source.tif")
    let source=engine.previewSource(FXEngine.demo(),edge:1200)
    try engine.context.writeTIFFRepresentation(of:source,to:input,format:.RGBA16,colorSpace:CGColorSpace(name:CGColorSpace.rommrgb)!,options:[:])
    var s=FXSettings.preset(7);s.density=0.4;s.rolloff=0.5;s.bloom=0.12;s.frameStyle=7
    let output=root.appendingPathComponent("result.tif")
    try engine.save(engine.load(input),input:input,output:output,settings:s,original:"/test/photo.nef",originalUUID:"virtual-A")
    let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.settings==s && recipe.originalUUID=="virtual-A","Recipe lost flare or source identity")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    try expect(quality.bitsPerComponent==16 && quality.colorProfile == (try FXSourceQuality.inspect(input,requireLightroomTIFF:true)).colorProfile,"Flare export lost precision/profile")
    let second=root.appendingPathComponent("reedit.tif")
    try engine.save(engine.load(input),input:input,output:second,settings:recipe.settings,original:recipe.original,originalUUID:recipe.originalUUID)
    try expect(pixelData(engine,try engine.load(output))==pixelData(engine,try engine.load(second)),"Re-edit pixels changed")
    let store=FXDraftStore(url:root.appendingPathComponent("draft.json"));try store.flush(FXDraft(original:recipe.original,originalUUID:recipe.originalUUID,settings:s))
    try expect(try store.read(original:recipe.original,uuid:recipe.originalUUID)?.settings==s,"Recovery lost flare settings")
    for invalidID in [-1,13] {
        var invalid=s;invalid.style=invalidID
        do { _=try invalid.validated();throw FXError.message("Accepted invalid style") }
        catch FXError.message(let m) where m != "Accepted invalid style" {}
    }
    var old=s;old.version=6;old.style=0;_=try old.validated()
    try encoder.encode(s).write(to:root.appendingPathComponent("UI-look.json"))
    print("PASS: 16-bit source-profile TIFF export, exact re-edit, saved recipe/draft and style validation")
    print("ALL FLARE TESTS PASSED")
}
