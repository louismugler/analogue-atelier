import AppKit
import CoreImage
import ImageIO

func frameCanvasTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine()
    func check(_ condition:Bool,_ message:String)throws {if !condition {throw FXError.message(message)}}
    let landscape=engine.previewSource(FXEngine.demo(),edge:480)
    let portrait=landscape.transformed(by:CGAffineTransform(rotationAngle:.pi/2))
        .transformed(by:CGAffineTransform(translationX:landscape.extent.height,y:0))
    var cases=0
    for style in 1...10 {for (name,source) in [("landscape",landscape),("portrait",portrait)] {
        for direction in 0...2 {for aspect in 1...5 {
            var s=FXSettings();s.frameStyle=style;s.frameAspect=aspect;s.frameOrientation=direction
            s.frameWidth=style==7 ? 0.23:style==10 ? 0.29:0.08
            s.frameCorner=0;s.frameWear=0;s.frameTexture=0;s.filmEdgeRoughness=0;s.filmFog=0;s.frameMarks=false
            let crop=FXEngine.frameCropRect(bounds:source.extent,settings:s)
            let cropped=FXEngine.frameSource(source,settings:s)
            let layout=FXEngine.frameLayout(bounds:source.extent,settings:s)
            let label="style \(style), \(name), direction \(direction), aspect \(aspect)"
            try check(source.extent.contains(crop),"Crop exceeds original: \(label)")
            try check(crop.width==source.extent.width || crop.height==source.extent.height,"Both crop axes shrank: \(label)")
            try check(abs(crop.midX-source.extent.midX)<=0.5 && abs(crop.midY-source.extent.midY)<=0.5,"Crop is off centre: \(label)")
            try check(cropped.extent.size==crop.size && cropped.extent.origin == .zero,"Crop changed pixel scale: \(label)")
            try check(FXEngine.frameCropRect(bounds:cropped.extent,settings:s)==cropped.extent,"Crop is not idempotent: \(label)")
            try check(FXEngine.frameLayout(bounds:cropped.extent,settings:s).canvas==layout.canvas,"Preview/export crop layout differs: \(label)")
            let ratio=FXEngine.frameAspectRatios[aspect]
            try check(abs(layout.canvas.width-ratio*layout.canvas.height)<=max(1,ratio),"Wrong canvas ratio: \(label)")
            var natural=s;natural.frameAspect=0;natural.frameOrientation=FXEngine.verticalFrame(bounds:source.extent,settings:s) ? 2:1
            let tight=FXEngine.frameLayout(bounds:cropped.extent,settings:natural)
            try check(layout.canvas.width-tight.canvas.width<=4 && layout.canvas.height-tight.canvas.height<=4,"Unfilled canvas bands: \(label)")
            let rendered=try engine.render(source,settings:s)
            try check(rendered.extent==layout.canvas,"Rendered canvas disagrees with preview: \(label)")
            let values=pixelData(engine,rendered)
            try check(values.allSatisfy{$0.isFinite},"Nonfinite frame: \(label)")
            try check(stride(from:3,to:values.count,by:4).allSatisfy{abs(values[$0]-1)<0.00001},"Transparent canvas: \(label)")
            // Inspect the whole photograph interior: a centre crop must keep
            // source pixels, with no stretched image or black letterboxing.
            // Taped Print intentionally overlays tape inside the photo edges.
            let inset:CGFloat=style==6 ? ceil(min(crop.width,crop.height)*0.18):3
            let interior=layout.photo.insetBy(dx:inset,dy:inset)
            let got=pixelData(engine,rendered.cropped(to:interior))
            let originalInterior=crop.insetBy(dx:inset,dy:inset)
            let expected=pixelData(engine,source.cropped(to:originalInterior))
            try check(got.count==expected.count && zip(got,expected).allSatisfy{abs($0-$1)<0.00002},"Photo stretched, padded or shifted: \(label)")
            cases += 1
        }}
    }}
    print("PASS: \(cases) frame/ratio/orientation cases; correct aspect, tight borders, centred pixel-preserving crop, opaque output")

    var geometryCases=0
    for (width,height) in [(4096,2731),(2731,4096),(6001,4001),(4001,6001),(241,159),(159,241)] {
        let bounds=CGRect(x:0,y:0,width:width,height:height)
        for style in 1...10 {for borderWidth in [0.0,0.04,0.23,0.35] {for orientation in 0...2 {for aspect in 1...5 {
            var look=FXSettings();look.frameStyle=style;look.frameWidth=borderWidth;look.frameOrientation=orientation;look.frameAspect=aspect
            let crop=FXEngine.frameCropRect(bounds:bounds,settings:look)
            let next=FXEngine.frameCropRect(bounds:CGRect(origin:.zero,size:crop.size),settings:look)
            try check(next.size==crop.size,"Repeated crop at odd/full resolution: \(width)×\(height), style \(style), width \(borderWidth), direction \(orientation), aspect \(aspect)")
            let layout=FXEngine.frameLayout(bounds:bounds,settings:look)
            let ratio=FXEngine.frameAspectRatios[aspect]
            try check(abs(layout.canvas.width-ratio*layout.canvas.height)<=max(1,ratio),"Full-resolution canvas ratio drift")
            geometryCases += 1
        }}}}
    }
    print("PASS: \(geometryCases) additional odd/full-resolution layouts and 0–35% border widths; crop is idempotent")

    // Explicit ratios must preserve cropping in presets/recovery, while older
    // recipes and Match Image must retain their original framing.
    var s=FXSettings();s.frameStyle=7;s.frameAspect=2;s.frameWidth=0.23
    let data=try JSONEncoder().encode(s)
    try check(try JSONDecoder().decode(FXSettings.self,from:data)==s,"Canvas crop setting did not round-trip")
    var legacyObject=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    legacyObject.removeValue(forKey:"frameAspectFill")
    let legacy=try JSONDecoder().decode(FXSettings.self,from:JSONSerialization.data(withJSONObject:legacyObject))
    try check(!legacy.frameAspectFill && FXEngine.frameSource(landscape,settings:legacy).extent==landscape.extent,"Old recipe acquired a crop")
    var match=s;match.frameAspect=0
    try check(FXEngine.frameSource(landscape,settings:match).extent==landscape.extent,"Match Image cropped source")
    let baseline=root.deletingLastPathComponent().appendingPathComponent("reproduction")
    for aspect in [0,1,2,4,5] {
        let request=try JSONDecoder().decode(RenderRequest.self,from:Data(contentsOf:baseline.appendingPathComponent("job-\(aspect).json")))
        let input=try engine.load(URL(fileURLWithPath:request.input))
        let before=try engine.load(baseline.appendingPathComponent("before-\(aspect).tif"))
        let restored=root.appendingPathComponent("legacy-\(aspect).tif")
        try engine.save(input,input:URL(fileURLWithPath:request.input),output:restored,settings:request.settings,original:request.original)
        let old=pixelData(engine,before),new=pixelData(engine,try engine.load(restored))
        try check(old.count==new.count && zip(old,new).allSatisfy{abs($0-$1)<0.00002},"Legacy \(aspect) render changed")
    }
    print("PASS: new crop round-trips; Match Image and 5 previous-build recipe renders preserved")

    // A hand-painted mask created on the working crop must keep the same key
    // when detection/export are handed the original full-resolution input.
    s.subject.enabled=true;s.bloom=0.2
    let cropped=FXEngine.frameSource(landscape,settings:s)
    s.subject.bitmap=try engine.subjects.blank(cropped,identity:"canvas-mask",engine:engine)
    let prepared=try engine.subjects.prepare(s,source:landscape,identity:"canvas-mask",engine:engine)
    try check(prepared.subject==s.subject,"Subject mask interpreted in uncropped coordinates")
    _=try engine.render(landscape,settings:prepared,identity:"canvas-mask")
    print("PASS: subject mask fingerprint and rendering use the same working crop")

    let sourceURL=root.appendingPathComponent("source-prophoto.tif")
    let space=CGColorSpace(name:CGColorSpace.rommrgb)!
    try engine.context.writeTIFFRepresentation(of:landscape,to:sourceURL,format:.RGBA16,colorSpace:space,options:[:])
    let quality=try FXSourceQuality.inspect(sourceURL,requireLightroomTIFF:true)
    for aspect in [1,2,4,5] {
        s=FXSettings();s.frameStyle=7;s.frameAspect=aspect;s.frameWidth=0.23;s.frameColor=0
        let input=try engine.load(sourceURL)
        let output=root.appendingPathComponent("canvas-\(aspect).tif")
        try engine.save(input,input:sourceURL,output:output,settings:s,original:sourceURL.path)
        let properties=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
        let layout=FXEngine.frameLayout(bounds:input.extent,settings:s)
        try check(properties.width==Int(layout.canvas.width) && properties.height==Int(layout.canvas.height),"TIFF dimensions differ from preview")
        try check(properties.bitsPerComponent==16 && properties.colorProfile==quality.colorProfile,"TIFF precision or profile changed")
        let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:output.path+".dunkelkammer.json")))
        try check(recipe.settings.frameAspectFill && recipe.settings.frameAspect==aspect,"Export lost canvas crop settings")
        try writeJPEG(engine,try engine.render(FXEngine.demo(),settings:s),to:root.appendingPathComponent("after-\(aspect).jpg"),width:1100,height:900)
        try JSONEncoder().encode(s).write(to:root.appendingPathComponent("ui-\(aspect).json"))
    }
    print("PASS: cropped TIFF dimensions, 16-bit ProPhoto RGB and saved recipe; previews for Square/Portrait/Widescreen/Cinema")
    print("ALL FRAME CANVAS TESTS PASSED")
}
