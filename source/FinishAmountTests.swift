import AppKit
import CoreImage
import ImageIO

func finishAmountTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let e=try FXEngine(),encoder=JSONEncoder(),decoder=JSONDecoder()
    func check(_ ok:Bool,_ message:String)throws {if !ok {throw FXError.message(message)}}
    func pixels(_ s:FXSettings)throws->[Float] {pixelData(e,try e.render(photo,settings:s,identity:"finish-test"))}
    func fails(_ name:String,_ action:()throws->Void)throws {
        do {try action()} catch {return}
        throw FXError.message("Accepted invalid \(name)")
    }
    let photo=e.previewSource(FXEngine.demo(),edge:360)
    let baseline=pixelData(e,photo)
    var look=FXSettings()
    look.exposure=0.25;look.rolloff=0.65;look.density=0.5;look.skinBias=0.5
    look.negativeLook=1;look.paperLook=2;look.printerCyan=0.1
    look.shadowAmount=0.15;look.highlightAmount=0.2
    look.optics.mode=5;look.optics.amount=0.6;look.optics.radius=0.02
    look.optics.aberration=0.65;look.motion.mode=1;look.motion.amount=0.5;look.motion.length=0.05
    look.prism=FXPrismSettings.preset(2)
    look.halation=0.5;look.bloom=0.35;look.intensity=0.4;look.leakAmount=0.3
    look.wear.amount=0.8;look.wear.dust=0.8;look.wear.scratches=0.7
    look.grain=0.55;look.vignette=0.5
    let all=Set(FXEffect.allCases)
    for effect in FXEffect.allCases {
        var only=look;only.bypassedEffects=all.subtracting([effect])
        let active=try pixels(only)
        try check(active != baseline,"\(effect.title) fixture has no visible effect")
        only.bypassedEffects.insert(effect)
        try check(try pixels(only)==baseline,"\(effect.title) bypass left pixels changed")
        only.bypassedEffects.remove(effect)
        try check(try pixels(only)==active,"\(effect.title) did not restore the exact look")
        // Persisted settings never have their effect values neutralized.
        var withoutBypasses=only;withoutBypasses.bypassedEffects=[]
        try check(withoutBypasses==look,"\(effect.title) bypass erased settings")
    }
    print("PASS: all 16 effect switches remove and restore their pixels without changing settings")

    var linked=FXSettings();linked.intensity=0.6;linked.linkedLight.enabled=true
    linked.linkedLight.threshold=0
    let extra=FXFlareLayer(name:"Second",controls:FXFlareControls(FXSettings.preset(1)))
    linked.flareLayers=[extra];linked.bypassedEffects=[.flares]
    try check(try pixels(linked)==baseline,"Bypassed linked or secondary flare still renders")
    linked.leakAmount=0.7
    var leakOnly=FXSettings();leakOnly.leakAmount=0.7
    try check(try pixels(linked)==pixels(leakOnly),"Flare bypass also disabled independent light leak")
    print("PASS: flare bypass covers linked sources and extra layers, with light leaks independent")

    let full=try pixels(look)
    for amount in [0.0,0.25,0.5,0.75,1.0] {
        var s=look;s.finishAmount=amount
        let got=try pixels(s)
        let error=zip(got.indices,got).map { i,v in abs(v-(baseline[i]+(full[i]-baseline[i])*Float(amount))) }.max()!
        try check(error<0.00001,"Finish Amount is not a linear-light blend: \(amount), \(error)")
        try check(s.finishAmount != 0 || got==baseline,"0% changes the starting photo")
        try check(s.finishAmount != 1 || got==full,"100% changes the full look")
    }
    // A zero mix must not require detection, including a stale manual matte.
    var zero=look;zero.finishAmount=0;zero.subject.enabled=true
    try check(try e.subjects.prepare(zero,source:photo,identity:"other",engine:e)==zero,"Zero mix attempted subject detection")
    try check(try pixels(zero)==baseline,"Zero mix required an unused subject mask")
    zero.finishAmount=1;zero.bypassedEffects=all
    try check(try e.subjects.prepare(zero,source:photo,identity:"other",engine:e)==zero,"All bypassed attempted subject detection")
    try check(try pixels(zero)==baseline,"All bypassed still required a subject mask")
    print("PASS: 0/25/50/75/100% blend, exact endpoints, and zero/all-bypassed subject short circuit")

    let scanBounds=CGRect(x:0,y:0,width:200,height:160)
    let scan=CIImage(color:CIColor(red:0.16,green:0.12,blue:0.08)).cropped(to:scanBounds)
    let scanURL=root.appendingPathComponent("border.png")
    try e.context.writePNGRepresentation(of:scan,to:scanURL,format:.RGBA8,colorSpace:e.displaySpace,options:[:])
    let border=try FXBorderScan.read(scanURL)
    for style in 0...11 {
        var s=look;s.frameStyle=style;s.frameTexture=0.65;s.frameWear=0.5;s.frameMarks=true
        if style==11 {s.borderScan=border}
        let atFull=try e.render(photo,settings:s)
        let fullPixels=pixelData(e,atFull)
        s.finishAmount=0
        let atZero=try e.render(photo,settings:s)
        try check(atZero.extent==atFull.extent,"Finish Amount resized frame \(style)")
        try check(pixelData(e,atZero)==pixelData(e,try e.frame(photo,settings:s)),"0% changed the frame or photograph \(style)")
        let zeroPixels=pixelData(e,atZero),layout=FXEngine.frameLayout(bounds:photo.extent,settings:s)
        let w=Int(atFull.extent.width),h=Int(atFull.extent.height)
        // Bitmap rows start at the top; Core Image frame coordinates start below.
        for y in 0..<h {for x in 0..<w where !layout.photo.contains(CGPoint(x:Double(x)+0.5,y:Double(h-y)-0.5)) {
            let i=(y*w+x)*4
            try check((0..<4).allSatisfy{abs(fullPixels[i+$0]-zeroPixels[i+$0])<0.000001},"Finish Amount faded frame \(style) at \(x),\(y), source \(photo.extent), layout \(layout), full \(Array(fullPixels[i..<i+4])), zero \(Array(zeroPixels[i..<i+4]))")
        }}
    }
    print("PASS: all 12 frame modes, markings, texture, wear and imported scan stay unchanged")

    var state=look;state.finishAmount=0.37;state.bypassedEffects=[.grain,.flares,.richness]
    state.snapshots=[FXLookSnapshot(name:"Subtle Finish",settings:state)]
    let encoded=try encoder.encode(state)
    try check(try decoder.decode(FXSettings.self,from:encoded).validated()==state,"Preset lost finish state")
    try check(state.restoring(state.snapshots[0])==state,"Snapshot did not restore finish state")
    let draft=FXDraftStore(url:root.appendingPathComponent("recovery.json"))
    try draft.flush(FXDraft(original:"fixture",originalUUID:nil,settings:state))
    try check(try draft.read(original:"fixture",uuid:nil)?.settings==state,"Recovery lost finish state")
    try draft.clear()
    let batch=root.appendingPathComponent("batch-settings.json")
    try FXWorkflow.writeSettings(state,to:batch.path)
    try check(try FXWorkflow.settings(at:batch.path)==state,"Batch lost finish state")
    var legacy=try JSONSerialization.jsonObject(with:encoder.encode(look)) as! [String:Any]
    legacy["version"]=11;legacy.removeValue(forKey:"finishAmount");legacy.removeValue(forKey:"bypassedEffects")
    let old=try decoder.decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacy)).validated()
    try check(old.finishAmount==1 && old.bypassedEffects.isEmpty,"Old presets changed defaults")
    try check(try pixels(old)==full,"Old presets changed rendering")
    for amount in [-0.01,1.01,Double.nan,Double.infinity] {
        var bad=state;bad.finishAmount=amount
        try fails("amount"){_=try bad.validated()}
    }
    var bad=state;bad.version=11
    try fails("older schema with finish controls"){_=try bad.validated()}
    legacy["bypassedEffects"]=["unknown-effect"]
    try fails("unknown effect"){_=try decoder.decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacy))}
    print("PASS: presets, snapshots, drafts, batch settings, legacy defaults and validation")

    let w=4096,h=64,space=CGColorSpace(name:CGColorSpace.rommrgb)!
    var samples=[UInt16](repeating:65535,count:w*h*4)
    for y in 0..<h {for x in 0..<w {
        let i=(y*w+x)*4;samples[i]=UInt16(18000+x*5);samples[i+1]=8000;samples[i+2]=4000
    }}
    let data=samples.withUnsafeBytes{Data($0)}
    let gradient=CIImage(bitmapData:data,bytesPerRow:w*8,size:CGSize(width:w,height:h),format:.RGBA16,colorSpace:space)
    let input=root.appendingPathComponent("source.tif"),output=root.appendingPathComponent("result.tif")
    try e.context.writeTIFFRepresentation(of:gradient,to:input,format:.RGBA16,colorSpace:space,options:[:])
    let bytes=try Data(contentsOf:input)
    var precision=FXSettings();precision.density=0.6;precision.rolloff=0.45;precision.grain=0.7
    precision.finishAmount=0.37;precision.bypassedEffects=[.grain]
    let source=try e.load(input)
    try e.save(source,input:input,output:output,settings:precision,original:"precision")
    let quality=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
    try check(quality.width==w && quality.height==h && quality.bitsPerComponent==16,"Export changed resolution or depth")
    try check(try quality.colorProfile==FXSourceQuality.inspect(input,requireLightroomTIFF:true).colorProfile,"Export changed source profile")
    let values=pixelData(e,try e.load(output))
    let levels=Set((0..<w).map{Int((values[$0*4]*65535).rounded())}).count
    try check(levels>1024,"Finish blending collapsed precision")
    let recipe=try decoder.decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
    try check(recipe.settings==precision,"TIFF recipe lost finish controls")
    let reopened=root.appendingPathComponent("re-edit.tif")
    try e.save(source,input:input,output:reopened,settings:recipe.settings,original:"precision")
    try check(pixelData(e,try e.load(reopened))==values,"Re-edit differs from saved render")
    try check(try Data(contentsOf:input)==bytes,"Input was changed")
    print("PASS: full-resolution 16-bit ProPhoto export, \(levels) gradient levels, identical re-edit and source preservation")
    print("ALL FINISH AMOUNT TESTS PASSED")
}
