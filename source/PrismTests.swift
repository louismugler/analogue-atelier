import AppKit
import CoreImage
import ImageIO

func prismTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(),encoder=JSONEncoder(),decoder=JSONDecoder()
    encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    func expect(_ condition:Bool,_ message:String) throws { if !condition { throw FXError.message(message) } }
    let fixtureKernel=CIColorKernel(source:"""
    kernel vec4 study(vec2 size) {
        vec2 q=destCoord()/size;
        vec3 bg=mix(vec3(0.5,0.12,0.025),vec3(0.025,0.18,0.28),smoothstep(0.0,1.0,q.x));
        bg*=0.6+q.y*0.5;
        float head=length((q-vec2(0.52,0.67))/vec2(0.14,0.15));
        float body=length((q-vec2(0.49,0.1))/vec2(0.31,0.45));
        float nose=length((q-vec2(0.66,0.66))/vec2(0.048,0.035));
        float neck=length((q-vec2(0.51,0.46))/vec2(0.075,0.15));
        float mask=1.0-smoothstep(0.985,1.01,min(min(head,body),min(nose,neck)));
        vec3 subject=vec3(0.014,0.022,0.032);
        subject+=vec3(0.1,0.035,0.01)*exp(-pow((q.x-0.61)*20.0,2.0));
        vec3 c=mix(bg,subject,mask);
        float eye=length((q-vec2(0.607,0.699))/vec2(0.011,0.005));
        c=mix(c,vec3(0.7,0.4,0.12),1.0-smoothstep(0.8,1.0,eye));
        return vec4(c,1.0);
    }
    """)!
    func fixture(_ width:Int,_ height:Int)->CIImage {
        fixtureKernel.apply(extent:CGRect(x:0,y:0,width:width,height:height),arguments:[CIVector(x:CGFloat(width),y:CGFloat(height))])!
    }
    let scene=fixture(280,400),base=pixelData(engine,scene)
    try expect(base.contains(where:{$0>0.1 && $0<0.9}),"Graphics services returned an empty image")
    try expect(try pixelData(engine,engine.render(scene,settings:FXSettings()))==base,"Prism default changed pixels")
    var object=try JSONSerialization.jsonObject(with:encoder.encode(FXSettings())) as! [String:Any]
    object.removeValue(forKey:"prism");object["version"]=7
    let legacy=try decoder.decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:object))
    try expect(try pixelData(engine,engine.render(scene,settings:legacy))==base,"Old recipe gained prism effects")
    for mode in 1...4 {
        var s=FXSettings();s.prism=FXPrismSettings.preset(mode);s.prism.amount=0
        try expect(try pixelData(engine,engine.render(scene,settings:s))==base,"Zero blend changed pixels")
    }
    print("PASS: disabled, zero-blend and v7 recipes are pixel-identical")
    var outputs=[[Float]]()
    let full=fixture(1400,2000)
    try writeJPEG(engine,full,to:root.appendingPathComponent("before.jpg"),width:560,height:800)
    for mode in 1...4 {
        var s=FXSettings();s.prism=FXPrismSettings.preset(mode)
        let image=try engine.render(scene,settings:s),values=pixelData(engine,image)
        try expect(image.extent==scene.extent && values.allSatisfy(\.isFinite),"Invalid prism geometry/pixels")
        try expect(zip(values,base).contains(where:{abs($0-$1)>0.01}),"Prism mode had no effect")
        try expect(stride(from:3,to:values.count,by:4).allSatisfy({values[$0]==1}),"Prism created transparent edges")
        outputs.append(values)
        try writeJPEG(engine,try engine.render(full,settings:s),to:root.appendingPathComponent("prism-\(mode).jpg"),width:560,height:800)
        try encoder.encode(s).write(to:root.appendingPathComponent("prism-\(mode).json"))
    }
    for a in 0..<4 { for b in 0..<a { try expect(outputs[a] != outputs[b],"Prism styles are identical") } }
    print("PASS: four distinct prism looks, full extent, finite pixels and opaque edges")
    let bounds=CGRect(x:0,y:0,width:320,height:240)
    let flat=CIImage(color:CIColor(red:0.3,green:0.3,blue:0.3,colorSpace:engine.workingSpace)!).cropped(to:bounds)
    for mode in 1...4 {
        var s=FXPrismSettings.preset(mode)
        if mode==4 {s.glow=0}
        let values=pixelData(engine,try engine.prism.render(flat,settings:s))
        let red=stride(from:0,to:values.count,by:4).map{values[$0]}
        try expect(red.allSatisfy({abs($0-0.3)<0.0002}),"Prism changed flat-field brightness: \(mode), \(red.min()!)...\(red.max()!)")
    }
    let black=CIImage(color:.black).cropped(to:bounds)
    let spot=CIImage(color:CIColor(red:1,green:0.1,blue:0.02,colorSpace:engine.workingSpace)!).cropped(to:CGRect(x:156,y:116,width:8,height:8)).composited(over:black)
    var p=FXPrismSettings.preset(1);p.amount=1;p.angle=0;p.spacing=0.25;p.softness=0;p.dispersion=0;p.glow=0
    let repeated=try engine.prism.render(spot,settings:p)
    for offset in [-60,0,60] {
        let x=160+offset,y=120+Int((Double(offset)*0.18).rounded())
        let value=pixelData(engine,repeated.cropped(to:CGRect(x:x,y:y,width:1,height:1)))[0]
        try expect(value>0.9,"Glass facet did not repeat subject at \(x),\(y): \(value)")
    }
    p=FXPrismSettings.preset(4);p.amount=1;p.glow=1;p.y=0.25;p.angle=0
    let band=try engine.prism.render(black,settings:p)
    let top=pixelData(engine,band.cropped(to:CGRect(x:160,y:180,width:1,height:1)))[0]
    let bottom=pixelData(engine,band.cropped(to:CGRect(x:160,y:60,width:1,height:1)))[0]
    try expect(top>0.2 && bottom<0.001,"Band vertical position is not measured from top")
    print("PASS: flat-field energy, real repeated image detail and top-origin band placement")
    for mode in 1...4 {
        p=FXPrismSettings.preset(mode);p.amount=1;p.angle=137;p.spacing=0.6;p.copies=5;p.dispersion=1;p.softness=1;p.x=0;p.y=1
        let shifted=scene.transformed(by:CGAffineTransform(translationX:31,y:-47))
        let values=pixelData(engine,try engine.prism.render(shifted,settings:p))
        try expect(values.allSatisfy(\.isFinite),"Extreme geometry generated non-finite values")
        let landscape=try engine.prism.render(fixture(400,240),settings:p)
        try expect(landscape.extent==CGRect(x:0,y:0,width:400,height:240),"Landscape bounds changed")
    }
    print("PASS: extreme controls, shifted extents and landscape images")
    // Compare preview geometry against a downsample of the full-resolution pass.
    for mode in 1...4 {
        p=FXPrismSettings.preset(mode)
        let high=fixture(560,800),low=engine.previewSource(high,edge:400)
        let renderedHigh=try engine.prism.render(high,settings:p)
        let renderedLow=try engine.prism.render(low,settings:p)
        let a=pixelData(engine,engine.previewSource(renderedHigh,edge:400)),b=pixelData(engine,renderedLow)
        let error=zip(a,b).reduce(Float(0)){$0+abs($1.0-$1.1)}/Float(a.count)
        try expect(error<0.015,"Preview and full-size prism differ too much: \(mode), \(error)")
        print("Preview mean error, mode \(mode): \(error)")
    }
    let input=root.appendingPathComponent("source.tif"),output=root.appendingPathComponent("result.tif")
    try engine.context.writeTIFFRepresentation(of:full,to:input,format:.RGBA16,colorSpace:CGColorSpace(name:CGColorSpace.rommrgb)!,options:[:])
    let originalBytes=try Data(contentsOf:input)
    var s=FXSettings();s.prism=FXPrismSettings.preset(1);s.density=0.3;s.rolloff=0.2;s.bloom=0.1;s.frameStyle=7
    try engine.save(engine.load(input),input:input,output:output,settings:s,original:input.path,originalUUID:"prism-source",sourceMode:.finish)
    let recipe=try decoder.decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.settings==s && recipe.sourceMode == .finish,"Prism recipe or finish mode lost")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    try expect(quality.bitsPerComponent==16 && quality.colorProfile == (try FXSourceQuality.inspect(input,requireLightroomTIFF:true)).colorProfile,"Prism TIFF lost precision/profile")
    let layout=FXEngine.frameLayout(bounds:full.extent,settings:s)
    try expect(quality.width==Int(layout.canvas.width) && quality.height==Int(layout.canvas.height),"Full-size output was reduced")
    let again=root.appendingPathComponent("reedit.tif")
    try engine.save(engine.load(input),input:input,output:again,settings:recipe.settings,original:recipe.original,originalUUID:recipe.originalUUID,sourceMode:.finish)
    try expect(pixelData(engine,try engine.load(output))==pixelData(engine,try engine.load(again)),"Prism re-edit not reproducible")
    try expect(try Data(contentsOf:input)==originalBytes,"Source changed")
    try FXWorkflow.writeSettings(s,to:root.appendingPathComponent("batch-look.json").path)
    try expect(try FXWorkflow.settings(at:root.appendingPathComponent("batch-look.json").path)==s,"Shared batch look lost prism")
    let store=FXDraftStore(url:root.appendingPathComponent("draft.json"))
    try store.flush(FXDraft(original:input.path,originalUUID:"prism-source",settings:s))
    try expect(try store.read(original:input.path,uuid:"prism-source")?.settings==s,"Recovery lost prism")
    for kind in 0...4 {
        var invalid=s
        if kind==0 {invalid.prism.spacing = .nan}
        if kind==1 {invalid.prism.copies=99}
        if kind==2 {invalid.prism.mode=5}
        if kind==3 {invalid.version=7}
        if kind==4 {invalid.prism.angle = .infinity}
        do { _=try invalid.validated();throw FXError.message("Accepted invalid prism") }
        catch FXError.message(let m) where m != "Accepted invalid prism" {}
    }
    print("PASS: full-size RGB16 ProPhoto TIFF, sharp frame, exact re-edit, batch preset, recovery and invalid-setting rejection")
    print("ALL PRISM TESTS PASSED")
}
