import AppKit
import CoreImage
import ImageIO

func lensMotionTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine(),encoder=JSONEncoder(),decoder=JSONDecoder()
    encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    func expect(_ yes:Bool,_ text:String) throws {if !yes {throw FXError.message(text)}}
    func pixels(_ image:CIImage,_ s:FXSettings)throws->[Float] {pixelData(engine,try engine.render(image,settings:s))}
    let b=CGRect(x:0,y:0,width:400,height:300)
    let black=CIImage(color:.black).cropped(to:b)
    let flat=CIImage(color:CIColor(red:0.3,green:0.3,blue:0.3,colorSpace:engine.workingSpace)!).cropped(to:b)
    func spot(_ x:Double,_ y:Double)->CIImage {
        CIImage(color:CIColor(red:1,green:0.7,blue:0.35,colorSpace:engine.workingSpace)!)
            .cropped(to:CGRect(x:x-3,y:y-3,width:6,height:6)).composited(over:black)
    }
    let point=spot(270,100),base=pixelData(engine,point)
    var oldObject=try JSONSerialization.jsonObject(with:encoder.encode(FXSettings())) as! [String:Any]
    oldObject.removeValue(forKey:"motion");oldObject.removeValue(forKey:"lensCharacter");oldObject["version"]=8
    let old=try decoder.decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:oldObject))
    try expect(try pixels(point,old)==base,"Legacy v8 gained a new effect")
    try expect(try pixels(point,FXSettings())==base,"Neutral defaults changed pixels")
    var results=[[Float]]()
    for mode in 1...3 {
        var s=FXSettings();s.motion=FXMotionSettings.preset(0);s.motion.mode=mode;s.motion.length=0.15;s.motion.amount=1;s.motion.angle=0
        let image=try engine.render(point,settings:s),data=pixelData(engine,image)
        try expect(image.extent==b && data.allSatisfy(\.isFinite),"Invalid motion extent/pixels")
        try expect(data != base,"Motion has no effect")
        try expect(stride(from:3,to:data.count,by:4).allSatisfy{data[$0]==1},"Motion created transparent edges")
        try expect(try data==pixels(point,s),"Motion is not repeatable")
        let uniform=try pixels(flat,s)
        try expect(stride(from:0,to:uniform.count,by:4).allSatisfy{abs(uniform[$0]-0.3)<0.0006},"Motion changes constant-field exposure")
        results.append(data)
        s.motion.amount=0;try expect(try pixels(point,s)==base,"Zero blend changes pixels")
        s.motion.amount=1;s.motion.length=0;try expect(try pixels(point,s)==base,"Zero travel changes pixels")
    }
    for a in 0..<3 {for c in 0..<a {try expect(results[a] != results[c],"Motion modes identical")}}
    func variance(_ data:[Float],axis:Int)->Double {
        var sum=0.0,mean=0.0,square=0.0
        for y in 0..<300 {for x in 0..<400 {
            let w=Double(data[(y*400+x)*4]),v=Double(axis==0 ? x:y)
            sum+=w;mean+=v*w;square+=v*v*w
        }}
        return square/sum-pow(mean/sum,2)
    }
    try expect(variance(results[0],axis:0)>variance(results[0],axis:1)*20,"Horizontal shutter is not directional")
    var s=FXSettings();s.motion=FXMotionSettings.preset(0);s.motion.angle=90;s.motion.amount=1;s.motion.length=0.15
    let vertical=try pixels(point,s)
    try expect(variance(vertical,axis:1)>variance(vertical,axis:0)*20,"Vertical shutter angle incorrect")
    s.motion.balance=1;s.motion.fade=1
    try expect(try pixels(point,s) != vertical,"Trail balance/fade ignored")
    print("PASS: v8/default neutrality, three deterministic shutter paths, directional geometry, zero controls, exposure and opacity")

    s=FXLensCharacterSettings.apply(0,to:FXSettings());s.optics.focus=0;s.optics.amount=1
    let side=spot(320,150),cat=try pixels(side,s)
    try expect(variance(cat,axis:1)>variance(cat,axis:0)*2,"Vintage bokeh is not tangential at the side")
    let top=try pixels(spot(200,250),s)
    try expect(variance(top,axis:0)>variance(top,axis:1)*2,"Vintage bokeh does not follow the field")
    let uniform=try pixels(flat,s)
    try expect(stride(from:0,to:uniform.count,by:4).allSatisfy{abs(uniform[$0]-0.3)<0.0006},"Vintage lens changes constant-field exposure")
    var noCat=s;noCat.lensCharacter.catEye=0
    try expect(try pixels(side,noCat) != cat,"Cat-eye control ignored")
    noCat.optics.swirl=0
    try expect(try pixels(side,noCat) != cat,"Swirl control ignored")
    s.optics.amount=0;try expect(try pixels(side,s)==pixelData(engine,side),"Zero lens blend changes pixels")
    print("PASS: field-oriented cat-eye bokeh, independent controls, flat-field energy and zero lens blend")

    // A tall focus ellipse protects a point above the centre, while the same
    // distance to the side remains blurred. Test using CI coordinates directly.
    s=FXLensCharacterSettings.apply(0,to:FXSettings());s.optics.focus=0.18;s.optics.feather=0.02;s.lensCharacter.focusAspect=2
    s.motion=FXMotionSettings.preset(2);s.motion.length=0.2
    let protected=spot(200,210),outside=spot(260,150)
    let p=try engine.render(protected,settings:s)
    try expect(pixelData(engine,p.cropped(to:CGRect(x:199,y:209,width:2,height:2)))==pixelData(engine,protected.cropped(to:CGRect(x:199,y:209,width:2,height:2))),"Focus ellipse did not preserve centre detail")
    try expect(try pixels(outside,s) != pixelData(engine,outside),"Ellipse incorrectly protects outside detail")
    s.optics.x=0.72;s.optics.y=0.25
    let moved=spot(288,225),movedResult=try engine.render(moved,settings:s)
    try expect(pixelData(engine,movedResult.cropped(to:CGRect(x:287,y:224,width:2,height:2)))==pixelData(engine,moved.cropped(to:CGRect(x:287,y:224,width:2,height:2))),"Focus placement has incorrect top-origin coordinates")
    s.optics.focus=0
    try expect(try pixels(moved,s) != pixelData(engine,moved),"Zero focus unexpectedly protects a subject")
    print("PASS: shared elliptical focus, exact protected detail, top-origin placement and zero-focus bypass")

    let fixtureKernel=CIColorKernel(source:"""
    kernel vec4 scene(vec2 size) {
        vec2 q=destCoord()/size;
        vec3 bg=vec3(0.018,0.04,0.028)+vec3(0.02,0.06,0.025)*q.y;
        for (int i=0;i<68;i++) {
            float n=float(i)+1.0;
            vec2 c=vec2(fract(sin(n*12.32)*437.13),fract(cos(n*6.28)*278.91));
            float r=0.0025+0.004*fract(n*0.618);
            float distance=length((q-c)*vec2(size.x/size.y,1.0));
            float dot=1.0-smoothstep(r*0.6,r,distance);
            bg+=dot*mix(vec3(1.8,0.8,0.2),vec3(0.4,1.1,0.8),fract(n*0.414));
        }
        float head=length((q-vec2(0.5,0.62))/vec2(0.095,0.14));
        float body=length((q-vec2(0.5,0.14))/vec2(0.2,0.32));
        float person=1.0-smoothstep(0.98,1.015,min(head,body));
        vec3 skin=vec3(0.3,0.13,0.07)*(0.55+q.x);
        vec3 colour=mix(bg,skin,person);
        float stripes=0.82+0.18*sin(q.y*220.0);
        colour=mix(colour,vec3(0.025,0.035,0.05)*stripes,person*(1.0-smoothstep(0.35,0.4,q.y)));
        return vec4(colour,1.0);
    }
    """)!
    func fixture(_ w:Int,_ h:Int)->CIImage {
        fixtureKernel.apply(extent:CGRect(x:0,y:0,width:w,height:h),arguments:[CIVector(x:CGFloat(w),y:CGFloat(h))])!
    }
    let full=fixture(1800,1200)
    try writeJPEG(engine,full,to:root.appendingPathComponent("before.jpg"),width:900,height:600)
    var looks=[FXSettings]()
    for i in 0..<3 {looks.append(FXLensCharacterSettings.apply(i,to:FXSettings()))}
    for i in 0..<4 {var t=FXSettings();t.motion=FXMotionSettings.preset(i);looks.append(t)}
    for (i,look) in looks.enumerated() {
        try writeJPEG(engine,try engine.render(full,settings:look),to:root.appendingPathComponent("look-\(i).jpg"),width:900,height:600)
        try encoder.encode(look).write(to:root.appendingPathComponent("look-\(i).json"))
        let high=fixture(800,600),low=engine.previewSource(high,edge:400)
        let a=pixelData(engine,engine.previewSource(try engine.render(high,settings:look),edge:400))
        let c=try pixels(low,look),error=zip(a,c).reduce(Float(0)){$0+abs($1.0-$1.1)}/Float(a.count)
        try expect(error<0.015,"Preview geometry differs too much: \(i), \(error)")
        print("Preview mean error, look \(i): \(error)")
    }
    var extreme=looks[0];extreme.optics.radius=0.045;extreme.optics.swirl=1;extreme.optics.highlights=1
    extreme.motion=FXMotionSettings.preset(1);extreme.motion.length=0.25;extreme.motion.angle=179;extreme.motion.balance = -1
    extreme.optics.x=0;extreme.optics.y=1;extreme.lensCharacter.focusAspect=2.5
    let shifted=fixture(220,360).transformed(by:CGAffineTransform(translationX:17,y:-29))
    let extremeResult=try engine.render(shifted,settings:extreme)
    try expect(extremeResult.extent==shifted.extent && pixelData(engine,extremeResult).allSatisfy(\.isFinite),"Extreme/portrait/shifted image failed")
    print("PASS: seven starting looks, preview/full-size consistency and extreme/portrait/shifted geometry")

    let input=root.appendingPathComponent("source.tif"),output=root.appendingPathComponent("result.tif")
    try engine.context.writeTIFFRepresentation(of:full,to:input,format:.RGBA16,colorSpace:CGColorSpace(name:CGColorSpace.rommrgb)!,options:[:])
    let sourceBytes=try Data(contentsOf:input)
    s=looks[0];s.motion=FXMotionSettings.preset(2);s.prism=FXPrismSettings.preset(1);s.prism.amount=0.2
    s.density=0.4;s.rolloff=0.3;s.bloom=0.08;s.frameStyle=7
    try engine.save(engine.load(input),input:input,output:output,settings:s,original:input.path,originalUUID:"lens-motion-fixture",sourceMode:.finish)
    let recipe=try decoder.decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try expect(recipe.settings==s,"Saved look lost motion/lens settings")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true),layout=FXEngine.frameLayout(bounds:full.extent,settings:s)
    try expect(quality.bitsPerComponent==16 && quality.width==Int(layout.canvas.width) && quality.height==Int(layout.canvas.height),"TIFF precision/dimensions changed")
    try expect(quality.colorProfile == (try FXSourceQuality.inspect(input,requireLightroomTIFF:true)).colorProfile,"TIFF profile lost")
    let again=root.appendingPathComponent("reedit.tif")
    try engine.save(engine.load(input),input:input,output:again,settings:recipe.settings,original:input.path,originalUUID:recipe.originalUUID,sourceMode:.finish)
    try expect(pixelData(engine,try engine.load(output))==pixelData(engine,try engine.load(again)),"Re-edit not reproducible")
    try expect(try Data(contentsOf:input)==sourceBytes,"Source changed")
    try FXWorkflow.writeSettings(s,to:root.appendingPathComponent("batch.json").path)
    try expect(try FXWorkflow.settings(at:root.appendingPathComponent("batch.json").path)==s,"Batch settings lost")
    let store=FXDraftStore(url:root.appendingPathComponent("draft.json"));try store.flush(FXDraft(original:input.path,originalUUID:"lens-motion-fixture",settings:s))
    try expect(try store.read(original:input.path,uuid:"lens-motion-fixture")?.settings==s,"Draft lost settings")
    for kind in 0...5 {
        var invalid=s
        if kind==0 {invalid.version=8}
        if kind==1 {invalid.motion.length = .nan}
        if kind==2 {invalid.motion.mode=5}
        if kind==3 {invalid.lensCharacter.focusAspect=0}
        if kind==4 {invalid.lensCharacter.catEye = .infinity}
        if kind==5 {invalid.optics.mode=6}
        do {_=try invalid.validated();throw FXError.message("Accepted invalid lens/motion")}
        catch FXError.message(let m) where m != "Accepted invalid lens/motion" {}
    }
    var preserved=s;preserved.optics.x=0.73;preserved=FXLensCharacterSettings.apply(1,to:preserved)
    try expect(preserved.motion==s.motion && preserved.prism==s.prism && preserved.density==s.density && preserved.frameStyle==s.frameStyle && preserved.optics.x==0.73,"Lens starting look overwrites unrelated work")
    let isolated=FXFlareCatalog.isolated(s)
    try expect(isolated.motion==FXMotionSettings() && isolated.optics==FXOpticsSettings() && isolated.lensCharacter==FXLensCharacterSettings(),"New effects leak into flare sample")
    print("PASS: full-resolution 16-bit profile-preserving TIFF, exact re-edit, original retention, batch, recovery, preset scope and validation")
    print("ALL SHUTTER AND VINTAGE LENS TESTS PASSED")
}
