import SwiftUI

struct FXPrismControls: View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        FXInspectorGroup(effect: .prism) {
            Picker("Prism Type",selection:Binding(get:{model.settings.prism.mode},set:{ mode in
                var settings=model.settings;settings.version=12;settings.prism.mode=mode
                if mode != 0 && settings.prism.amount==0 { settings.prism=FXPrismSettings.preset(mode) }
                model.settings=settings
            })) {
                Text("Off").tag(0);Text("Glass Facets").tag(1);Text("Prism Reflections").tag(2)
                Text("Spectral Halo").tag(3);Text("Light Band").tag(4)
            }
            Menu("Prism Starting Looks") {
                ForEach(1...4,id:\.self) { mode in
                    Button(["Glass Portrait","Soft Reflections","Warm Spectral Halo","Amber Light Band"][mode-1]) {
                        var s=model.settings;s.version=12;s.prism=FXPrismSettings.preset(mode);model.settings=s
                        model.undoManager?.setActionName("Prism Starting Look")
                    }
                }
            }.help("Changes only the prism controls; keeps the rest of your look.")
            if model.settings.prism.mode != 0 {
                FXSlider(name:"Blend",value:model.featureValue(\.prism.amount),range:0...1,context:"Prism")
                FXSlider(name:model.settings.prism.mode==3 ? "Halo Separation" : "Spacing",value:model.featureValue(\.prism.spacing),range:0.02...0.6,context:"Prism")
                FXSlider(name:"Angle",value:model.featureValue(\.prism.angle),range:-180...180,suffix:"°",multiplier:1,context:"Prism")
                if model.settings.prism.mode<=2 {
                    Picker("Images",selection:model.featureValue(\.prism.copies)) {
                        ForEach(2...5,id:\.self) { Text(String($0)).tag($0) }
                    }
                }
                FXSlider(name:"Softness",value:model.featureValue(\.prism.softness),range:0...1,context:"Prism")
                FXSlider(name:"Colour Separation",value:model.featureValue(\.prism.dispersion),range:0...1,context:"Prism")
                if model.settings.prism.mode==4 {
                    FXSlider(name:"Band Width",value:model.featureValue(\.prism.bandWidth),range:0.02...0.6)
                }
                DisclosureGroup("Position & Glow",isExpanded:$model.prismDetailsExpanded) {
                    if model.settings.prism.mode==1 || model.settings.prism.mode==4 {
                        FXSlider(name:"Horizontal",value:model.featureValue(\.prism.x),range:0...1,context:"Prism Position")
                        FXSlider(name:"Vertical",value:model.featureValue(\.prism.y),range:0...1,context:"Prism Position")
                    }
                    FXSlider(name:"Glow",value:model.featureValue(\.prism.glow),range:0...1,context:"Prism")
                    FXSlider(name:"Warmth",value:model.featureValue(\.prism.warmth),range:0...1,context:"Prism")
                        .disabled(model.settings.prism.glow==0)
                }
                .accessibilityAction(named:Text("Toggle Prism Details")) { model.prismDetailsExpanded.toggle() }
                Button("Reset Prism") {
                    var s=model.settings;s.prism=FXPrismSettings();model.settings=s
                    model.undoManager?.setActionName("Reset Prism")
                }
            }
            Text(model.settings.prism.mode==3 ?
                 "Coloured halos follow contrast edges. Silhouettes against a plain background give the strongest outline; this does not isolate a person automatically." :
                 "Glass Facets repeats the scene through overlapping panes. Reflections blends displaced copies. Light Band adds a soft streak of refracted detail and light. Frames added here stay outside the effect.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
