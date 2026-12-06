import SwiftUI

struct FXMotionControls: View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        FXInspectorGroup(effect: .motion) {
            Picker("Shutter Motion",selection:Binding(get:{model.settings.motion.mode},set:{ mode in
                var s=model.settings;s.version=12;s.motion.mode=mode
                if mode != 0 && s.motion.amount==0 {s.motion.amount=0.85}
                model.settings=s
            })) {
                Text("Off").tag(0);Text("Directional").tag(1)
                Text("Handheld Drift").tag(2);Text("Zoom Drag").tag(3);Text("Drawn Path").tag(4)
            }
            Menu("Motion Starting Looks") {
                ForEach(0..<4,id:\.self) { look in
                    Button(["Slow Shutter","Handheld Drag","Panning Background","Zoom Drag"][look]) {
                        var s=model.settings;s.version=12;s.motion=FXMotionSettings.preset(look);model.settings=s
                        model.undoManager?.setActionName("Motion Starting Look")
                    }
                }
            }.help("Changes only shutter motion. Use Subject → Slow Shutter → Background for automatic subject protection.")
            if model.settings.motion.mode != 0 {
                if model.settings.motion.mode==4 {FXShutterPad()}
                FXSlider(name:"Blend",value:model.featureValue(\.motion.amount),range:0...1,context:"Motion")
                FXSlider(name:"Trail Length",value:model.featureValue(\.motion.length),range:0...0.25,decimals:1,context:"Motion")
                if model.settings.motion.mode != 3 {
                    FXSlider(name:"Direction",value:model.featureValue(\.motion.angle),range:-180...180,suffix:"°",multiplier:1,context:"Motion")
                }
                if model.settings.motion.mode==2 {
                    FXSlider(name:"Drift Curve",value:model.featureValue(\.motion.curve),range:0...1,context:"Motion")
                }
                FXSlider(name:"Protect Focus Area",value:model.featureValue(\.motion.protection),range:0...1,context:"Motion")
                    .disabled(model.settings.subject.enabled && model.settings.subject.motion != 0)
                DisclosureGroup("Trail Detail",isExpanded:$model.motionDetailsExpanded) {
                    FXSlider(name:"Trail Balance",value:model.featureValue(\.motion.balance),range:-1...1,context:"Motion")
                    FXSlider(name:"Trail Fade",value:model.featureValue(\.motion.fade),range:0...1,context:"Motion")
                }.accessibilityAction(named:Text("Toggle Trail Detail")) {model.motionDetailsExpanded.toggle()}
                Button("Reset Shutter Motion") {
                    var s=model.settings;s.motion=FXMotionSettings();model.settings=s
                    model.undoManager?.setActionName("Reset Shutter Motion")
                }
            }
            Text("Trail Length controls image travel, not a camera shutter speed. Lower Blend keeps a sharper exposure visible. Protect Focus Area keeps the ellipse below sharper; zero blurs the whole image. New frames stay sharp.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
