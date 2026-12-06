import AppKit
import CoreImage

func batchFilmstripTests(_ root:URL) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    let engine=try FXEngine()
    let one=root.appendingPathComponent("one.tif"),two=root.appendingPathComponent("two.tif")
    try engine.save(FXEngine.demo(),input:nil,output:one,settings:FXSettings(),original:"one")
    try engine.save(FXEngine.demo().cropped(to:CGRect(x:0,y:0,width:600,height:900)),input:nil,output:two,settings:FXSettings(),original:"two")
    let photos=[FXBatchPhoto(input:one.path,original:"/original/one.nef",originalUUID:"one"),
                FXBatchPhoto(input:two.path,original:"/original/two.nef",originalUUID:"two"),
                FXBatchPhoto(input:root.appendingPathComponent("missing.tif").path,original:"/original/missing.nef",originalUUID:"missing")]
    let manifest=root.appendingPathComponent("photos.json")
    try JSONEncoder().encode(photos).write(to:manifest)
    let job=FXJob(input:one.path,output:root.appendingPathComponent("unused.tif").path,response:root.appendingPathComponent("response").path,original:photos[0].original,originalUUID:"one",batchSettings:root.appendingPathComponent("look.json").path,batchCount:"3",batchPhotosPath:manifest.path,recoveryPath:root.appendingPathComponent("draft.json").path)
    func wait(_ condition:()->Bool) throws {
        let until=Date().addingTimeInterval(45)
        while !condition(),Date()<until {RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
        guard condition() else {throw FXError.message("Timed out waiting for filmstrip.")}
    }
    let model=try EditorModel(job:job)
    try wait {!model.previewBusy}
    model.settings.grain=0.31
    let shared=model.settings
    model.selectBatchPhoto(1)
    model.apply() // Applying during a load must not commit the previous photo's state.
    precondition(!FileManager.default.fileExists(atPath:job.batchSettings!))
    try wait {!model.batchLoading && !model.previewBusy}
    precondition(model.batchSelection==1 && model.title=="two.nef" && model.dimensions=="600 × 900")
    precondition(model.settings==shared && model.renderIdentity=="two" && model.subjectIdentity=="two")
    precondition(model.preview != nil && model.errorMessage==nil)
    print("PASS: source, title, dimensions and subject identity switch; shared settings survive; apply is blocked while loading")
    model.selectBatchPhoto(0);model.selectBatchPhoto(1);model.selectBatchPhoto(0)
    try wait {!model.batchLoading && !model.previewBusy}
    precondition(model.batchSelection==0 && model.renderIdentity=="one" && model.settings==shared)
    print("PASS: rapid switching keeps the last requested source")
    model.selectBatchPhoto(2)
    try wait {!model.batchLoading && !model.previewBusy}
    precondition(model.errorMessage != nil && model.batchSelection==0 && model.preview != nil)
    precondition(model.settings==shared)
    print("PASS: missing source keeps the last working photo and reports an error")
    try wait {model.batchThumbnails.count==2}
    print("PASS: valid filmstrip thumbnails generated")
    // Fixture for visual review of the actual editor.
    let object:[String:Any] = ["input":one.path,"output":job.output,"response":job.response,"original":job.original,"originalUUID":"one","batchSettings":job.batchSettings!,"batchCount":"3","batchPhotosPath":manifest.path,"recoveryPath":root.appendingPathComponent("ui-draft.json").path]
    try JSONSerialization.data(withJSONObject:object).write(to:root.appendingPathComponent("ui-job.json"))
}
