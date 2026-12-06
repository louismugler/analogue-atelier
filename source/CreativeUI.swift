import AppKit
import SwiftUI

extension EditorModel {
    var currentFlare:FXSettings {
        guard selectedFlareID != "primary",let layer=settings.flareLayers.first(where:{$0.id==selectedFlareID}) else {
            return FXFlareCatalog.isolated(settings)
        }
        var s=layer.controls.settings;s.primaryFlareEnabled=layer.enabled
        return s
    }
    var flareNames:[(String,String)] { [("primary",settings.primaryFlareName)] + settings.flareLayers.map {($0.id,$0.name)} }
    func updateFlare(_ s:FXSettings) {
        var next=settings;next.version=12
        if selectedFlareID=="primary" {FXFlareControls(s).write(to:&next);next.primaryFlareEnabled=s.primaryFlareEnabled}
        else if let i=next.flareLayers.firstIndex(where:{$0.id==selectedFlareID}) {
            next.flareLayers[i].controls=FXFlareControls(s);next.flareLayers[i].enabled=s.primaryFlareEnabled
        }
        settings=next
    }
    func flareValue<T>(_ path:WritableKeyPath<FXSettings,T>)->Binding<T> {
        Binding(get:{self.currentFlare[keyPath:path]},set:{var s=self.currentFlare;s[keyPath:path]=$0;self.updateFlare(s)})
    }
    var flareName:Binding<String> {
        Binding(get:{self.flareNames.first(where:{$0.0==self.selectedFlareID})?.1 ?? "Flare"},set:{value in
            var s=self.settings;s.version=12
            if self.selectedFlareID=="primary" {s.primaryFlareName=String(value.prefix(48))}
            else if let i=s.flareLayers.firstIndex(where:{$0.id==self.selectedFlareID}) {s.flareLayers[i].name=String(value.prefix(48))}
            self.settings=s
        })
    }
    func addFlare(duplicate:Bool=false) {
        guard settings.flareLayers.count<7 else {return}
        window?.makeFirstResponder(nil)
        var light=duplicate ? currentFlare:FXSettings.preset(0)
        if !duplicate {light.x=0.25;light.y=0.3}
        var layer=FXFlareLayer(name:duplicate ? String((flareName.wrappedValue+" Copy").prefix(48)):"Flare \(settings.flareLayers.count+2)",controls:FXFlareControls(light))
        layer.enabled=duplicate ? currentFlare.primaryFlareEnabled:true
        var s=settings;s.version=12;s.flareLayers.append(layer);settings=s
        selectedFlareID=layer.id
        undoManager?.setActionName(duplicate ? "Duplicate Flare":"Add Flare")
    }
    func removeFlare() {
        window?.makeFirstResponder(nil)
        var s=settings;s.version=12
        if selectedFlareID=="primary" {
            if !s.flareLayers.isEmpty {
                let replacement=s.flareLayers.removeFirst();replacement.controls.write(to:&s)
                s.primaryFlareName=replacement.name;s.primaryFlareEnabled=replacement.enabled
            } else {
                FXFlareControls(FXSettings()).write(to:&s);s.primaryFlareName="Flare 1";s.primaryFlareEnabled=true
            }
        } else {s.flareLayers.removeAll{$0.id==selectedFlareID}}
        selectedFlareID="primary";settings=s
        undoManager?.setActionName("Remove Flare")
    }
    func storeSnapshot(name:String) {
        guard settings.snapshots.count<8 else {return}
        window?.makeFirstResponder(nil)
        let trimmed=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let name=trimmed.isEmpty ? "Look \(settings.snapshots.count+1)":String(trimmed.prefix(48))
        var s=settings;s.version=12
        s.snapshots.append(FXLookSnapshot(name:name,settings:s));settings=s
        undoManager?.setActionName("Save Look Snapshot")
    }
    func restoreSnapshot(_ snapshot:FXLookSnapshot) {
        window?.makeFirstResponder(nil)
        settings=settings.restoring(snapshot);showOriginal=false;comparison=false
        undoManager?.setActionName("Restore Look Snapshot")
        status="Restored \(snapshot.name) · Other snapshots retained"
    }
    func snapshotName(_ id:String)->Binding<String> {
        Binding(get:{self.settings.snapshots.first{$0.id==id}?.name ?? ""},set:{value in
            guard let i=self.settings.snapshots.firstIndex(where:{$0.id==id}) else {return}
            self.settings.snapshots[i].name=String(value.prefix(48))
        })
    }
    func removeSnapshot(_ id:String) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        settings.snapshots.removeAll{$0.id==id};undoManager?.setActionName("Remove Look Snapshot")
    }
    func requestSnapshotPreviews() {
        snapshotRevision+=1
        let generation=snapshotRevision,looks=settings.snapshots,source=engine.previewSource(small,edge:650)
        let identity=subjectIdentity,fullSource=subjectSource
        snapshotBusy=true
        queue.async { [weak self] in
            guard let self else {return}
            do {
                var images=[String:NSImage]()
                for look in looks {
                    let settings=try self.engine.subjects.prepare(look.settings,source:fullSource,identity:identity,engine:self.engine)
                    images[look.id]=try self.engine.display(self.engine.render(source,settings:settings,identity:identity))
                }
                DispatchQueue.main.async {
                    guard self.snapshotRevision==generation else {return}
                    self.snapshotImages=images;self.snapshotBusy=false
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.snapshotRevision==generation else {return}
                    self.snapshotBusy=false;self.errorMessage=error.localizedDescription
                }
            }
        }
    }
}

struct FXFlareLayersView:View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        FXInspectorGroup("Flare Layers") {
            Picker("Selected Flare",selection:$model.selectedFlareID) {
                ForEach(model.flareNames,id:\.0) {id,name in Text(name.isEmpty ? "Untitled Flare":name).tag(id)}
            }
            TextField("Layer Name",text:model.flareName)
            Toggle("Layer Visible",isOn:model.flareValue(\.primaryFlareEnabled))
            HStack {
                Button("Add",action:{model.addFlare()}).accessibilityLabel("Add Flare Layer")
                Button("Duplicate",action:{model.addFlare(duplicate:true)}).accessibilityLabel("Duplicate Flare Layer")
            }.disabled(model.settings.flareLayers.count>=7)
            Button("Remove",action:model.removeFlare).accessibilityLabel("Remove Flare Layer")
            Text("Up to eight lights. Controls, image placement and the black preview follow the selected layer. Every layer has its own visibility, source link and mask.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FXSnapshotSheet:View {
    @ObservedObject var model:EditorModel
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Look Snapshots").font(.title2.bold())
                Spacer()
                Button("Done") {dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text("Compare saved looks side by side. Restore returns all effects and frames to that look; your other snapshots stay available.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Name this look",text:$model.snapshotDraftName).textFieldStyle(.roundedBorder)
                Button("Save Current Look") {model.storeSnapshot(name:model.snapshotDraftName);model.snapshotDraftName=""}
                    .disabled(model.settings.snapshots.count>=8 || model.busy || model.previewBusy || model.subjectProblem != nil)
                Text("\(model.settings.snapshots.count)/8").monospacedDigit().foregroundStyle(.secondary)
            }
            Divider()
            if model.settings.snapshots.isEmpty {
                VStack(spacing:10) {
                    Image(systemName:"square.stack.3d.up").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Save your first look, then experiment.").font(.headline)
                    Text("Snapshots travel with presets, re-edits and recovery.").foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:16) {
                        ForEach(model.settings.snapshots) {snapshot in
                            VStack(spacing:8) {
                                ZStack {
                                    Color(nsColor:.underPageBackgroundColor)
                                    if let image=model.snapshotImages[snapshot.id] {
                                        Image(nsImage:image).resizable().aspectRatio(contentMode:.fit)
                                            .accessibilityLabel("Snapshot preview: \(snapshot.name)")
                                    } else {ProgressView()}
                                }.frame(height:195).clipShape(RoundedRectangle(cornerRadius:8))
                                TextField("Snapshot Name",text:model.snapshotName(snapshot.id)).textFieldStyle(.roundedBorder)
                                    .accessibilityLabel("Rename \(snapshot.name)")
                                HStack {
                                    Button("Restore") {model.restoreSnapshot(snapshot);dismiss()}
                                        .accessibilityLabel("Restore \(snapshot.name)")
                                    Spacer()
                                    Button {model.removeSnapshot(snapshot.id)} label:{Image(systemName:"trash")}
                                        .accessibilityLabel("Delete \(snapshot.name)").help("Remove snapshot (Undo is available)")
                                }
                            }.padding(10).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
                        }
                    }
                }
            }
            Text("Previews use this photo’s current source. Snapshots store effects, not a frozen copy of the RAW or Lightroom adjustments.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(width:760,height:620)
        .onAppear {model.requestSnapshotPreviews()}
        .onChange(of:model.settings.snapshots.map{$0.settings}) {_ in model.requestSnapshotPreviews()}
    }
}

struct FXShutterPad:View {
    @EnvironmentObject var model:EditorModel
    private var points:[FXPathPoint] {model.shutterStroke.isEmpty ? model.settings.motion.path:model.shutterStroke}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            GeometryReader {geo in
                ZStack {
                    RoundedRectangle(cornerRadius:8).fill(Color(nsColor:.underPageBackgroundColor))
                    Path {path in
                        for n in 1..<4 {
                            let t=CGFloat(n)/4
                            path.move(to:CGPoint(x:geo.size.width*t,y:0));path.addLine(to:CGPoint(x:geo.size.width*t,y:geo.size.height))
                            path.move(to:CGPoint(x:0,y:geo.size.height*t));path.addLine(to:CGPoint(x:geo.size.width,y:geo.size.height*t))
                        }
                    }.stroke(.secondary.opacity(0.2),lineWidth:1)
                    Path {path in
                        for (i,p) in points.enumerated() {
                            let point=CGPoint(x:p.x*geo.size.width,y:p.y*geo.size.height)
                            if i==0 {path.move(to:point)} else {path.addLine(to:point)}
                        }
                    }.stroke(Color.accentColor,style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round))
                    if let p=points.first {
                        Circle().fill(.green).frame(width:9,height:9).position(x:p.x*geo.size.width,y:p.y*geo.size.height)
                    }
                    if let p=points.last {
                        Circle().fill(.orange).frame(width:9,height:9).position(x:p.x*geo.size.width,y:p.y*geo.size.height)
                    }
                }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged {v in
                    let p=FXPathPoint(x:min(1,max(0,v.location.x/geo.size.width)),y:min(1,max(0,v.location.y/geo.size.height)))
                    if model.shutterStroke.isEmpty {model.window?.makeFirstResponder(nil);model.shutterStroke=[p]}
                    else if let last=model.shutterStroke.last,hypot(p.x-last.x,p.y-last.y)>0.003 {
                        model.shutterStroke.append(p)
                        if model.shutterStroke.count>512 {model.shutterStroke=FXShutterPath.resample(model.shutterStroke,count:256)}
                    }
                }.onEnded {_ in
                    if model.shutterStroke.count>1,FXShutterPath.length(model.shutterStroke)>0.01 {commit(FXShutterPath.resample(model.shutterStroke,count:128))}
                    model.shutterStroke=[]
                })
                .accessibilityElement(children:.ignore).accessibilityLabel("Shutter Path Drawing Pad")
                .accessibilityHint("Drag to draw a path. Green is the start; orange is the end. Path shapes are also available in the menu below.")
            }.aspectRatio(1,contentMode:.fit).frame(maxHeight:250)
            HStack {
                Menu("Path Shapes") {
                    Button("Straight") {commit(FXShutterPath.line)}
                    Button("Arc") {commit(FXShutterPath.preset(0))}
                    Button("S-Curve") {commit(FXShutterPath.preset(1))}
                    Button("Loop") {commit(FXShutterPath.preset(2))}
                }
                Button("Reverse") {commit(Array(model.settings.motion.path.reversed()))}
                Button("Smooth") {commit(FXShutterPath.smooth(model.settings.motion.path))}
            }
            Text("Draw here to replace the path. Green → orange follows the visible trail. Trail Length sets total travel; Direction rotates the shape. Your drawing is saved with the look.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func commit(_ points:[FXPathPoint]) {
        guard FXShutterPath.length(points)>0.001 else {return}
        var s=model.settings;s.version=12;s.motion.path=points;s.motion.mode=4
        model.settings=s;model.undoManager?.setActionName("Draw Shutter Path")
    }
}
