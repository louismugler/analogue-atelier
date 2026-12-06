import AppKit
import SwiftUI

extension EditorModel {
    var subjectIdentity:String {renderIdentity}

    func detectSubject() {
        guard !busy, !batchLoading else {return}
        subjectForceDetection=true
        if !settings.subject.enabled {settings.version=12;settings.subject.enabled=true}
        else {requestPreview()}
        showSubjectMask=true;detailPreview=false;showOriginal=false;comparison=false
    }

    func paintEmptySubject() {
        guard !busy, !batchLoading else {return}
        busy=true
        let source=subjectSource,identity=subjectIdentity
        queue.async { [weak self] in
            guard let self else {return}
            do {
                let bitmap=try self.engine.subjects.blank(source,identity:identity,engine:self.engine)
                DispatchQueue.main.async {
                    var s=self.settings;s.version=12;s.subject.enabled=true
                    s.subject.bitmap=bitmap;s.subject.strokes=[]
                    self.busy=false;self.settings=s;self.subjectProblem=nil
                    self.beginSubjectBrush();self.requestPreview()
                    self.undoManager?.setActionName("Paint Subject Selection")
                }
            } catch {
                DispatchQueue.main.async {self.busy=false;self.errorMessage=error.localizedDescription}
            }
        }
    }

    func beginSubjectBrush() {
        subjectBrush=true;showSubjectMask=true
        detailPreview=false;showOriginal=false;comparison=false
        pickingLight=false;placingFocus=false;maskOverlayTarget=nil
    }

    func addSubjectStroke(_ points:[FXPathPoint]) {
        guard !points.isEmpty,settings.subject.bitmap != nil else {return}
        window?.makeFirstResponder(nil)
        guard settings.subject.strokes.count<256 else {
            errorMessage="This selection has 256 brush strokes. Undo or clear corrections before painting more.";return
        }
        var s=settings;s.version=12
        s.subject.strokes.append(FXSubjectStroke(points:points,radius:subjectBrushRadius,erase:subjectErase))
        settings=s;undoManager?.setActionName(subjectErase ? "Subtract from Subject":"Add to Subject")
    }
}

struct FXSubjectControls:View {
    @EnvironmentObject var model:EditorModel
    private func target(_ title:String,_ path:WritableKeyPath<FXSettings,Int>)->some View {
        Picker(title,selection:model.featureValue(path)) {
            Text("Entire Image").tag(0);Text("Subject").tag(1);Text("Background").tag(2)
        }
    }
    var body:some View {
        Group {
            Section {
                Toggle("Subject-Aware Effects",isOn:model.featureValue(\.subject.enabled))
                Button("Detect Subject",action:model.detectSubject)
                    .disabled(model.previewBusy)
                Menu("Selection Options") {
                    Button("Paint from Empty", action: model.paintEmptySubject)
                        .disabled(model.previewBusy)
                }
                if model.settings.subject.enabled {
                    Text(model.subjectProblem ?? (model.previewBusy ? "Preparing subject-aware preview…" :
                        model.settings.subject.bitmap?.manual == true ? "Painted selection · Saved with this photo" : "Subject selection ready · Saved with this photo"))
                        .font(.caption).foregroundStyle(model.subjectProblem == nil ? Color.secondary:Color.orange)
                    Toggle("Show Subject Mask",isOn:$model.showSubjectMask)
                    FXSlider(name:"Edge Feather",value:model.featureValue(\.subject.feather),range:0...0.03,decimals:2)
                    FXSlider(name:"Expand / Contract",value:model.featureValue(\.subject.expansion),range:-0.03...0.03,decimals:2)
                }
            } header:{Text("Subject Selection")} footer:{
                Text("Automatic selection includes prominent foreground objects. Pink shows the subject. Inspect hair and edges; use the brush to correct them. Detection runs on this Mac.")
            }
            if model.settings.subject.enabled {
                FXInspectorGroup("Apply Effects To") {
                    target("Lens Character",\.subject.lens)
                    target("Slow Shutter",\.subject.motion)
                    target("Prism",\.subject.prism)
                    target("Bloom",\.subject.bloom)
                    target("Halation",\.subject.halation)
                    target("Flares & Light Leaks",\.subject.light)
                    target("Film Color",\.subject.color)
                    Text("Background keeps the selected subject unchanged by that effect. Enable the effect in its own tab. Subject selection replaces the focus ellipse for targeted Lens and Slow Shutter effects; local effect masks still apply.").font(.caption).foregroundStyle(.secondary)
                }
                FXInspectorGroup("Refine Selection", onCollapse: {
                    model.subjectBrush = false
                    model.subjectStroke = []
                }) {
                    Toggle("Paint Corrections",isOn:Binding(get:{model.subjectBrush},set:{
                        if $0 {model.beginSubjectBrush()} else {model.subjectBrush=false;model.subjectStroke=[]}
                    })).disabled(model.settings.subject.bitmap == nil || model.previewBusy)
                    if model.subjectBrush {
                        Picker("Brush",selection:$model.subjectErase) {
                            Text("Add to Subject").tag(false);Text("Subtract").tag(true)
                        }
                        FXSlider(name:"Brush Radius",value:$model.subjectBrushRadius,range:0.002...0.15,decimals:1)
                        Text("Paint directly on the photo in Fit view. Each stroke can be undone with ⌘Z.")
                            .font(.caption).foregroundStyle(.secondary)
                        DisclosureGroup("Keyboard Brush Placement",isExpanded:$model.subjectKeyboardExpanded) {
                            FXSlider(name:"Brush Horizontal",value:$model.subjectStampX,range:0...1)
                            FXSlider(name:"Brush Vertical",value:$model.subjectStampY,range:0...1)
                            Button("Stamp Brush") {model.addSubjectStroke([FXPathPoint(x:model.subjectStampX,y:model.subjectStampY)])}
                                .disabled(model.settings.subject.bitmap == nil || model.previewBusy)
                        }.accessibilityAction(named:Text("Toggle Keyboard Brush Placement")) {model.subjectKeyboardExpanded.toggle()}
                    }
                    Button("Clear Brush Corrections") {
                        model.window?.makeFirstResponder(nil)
                        model.settings.subject.strokes=[]
                        model.undoManager?.setActionName("Clear Subject Corrections")
                    }.disabled(model.settings.subject.strokes.isEmpty)
                    Text("\(model.settings.subject.strokes.count) / 256 strokes").font(.caption).foregroundStyle(.secondary)
                    Text("Brush corrections belong to this photo. Automatic batches detect each new photo separately. Painted-only masks need individual editing. Strong background blur may still spread colours near edges; hidden background is not reconstructed.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
