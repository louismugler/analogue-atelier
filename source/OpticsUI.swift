import SwiftUI

struct FXWearControls: View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        FXInspectorGroup(effect: .wear) {
            FXSlider(name:"Amount",value:model.featureValue(\.wear.amount),range:0...1,context:"Dust and Scratches")
            DisclosureGroup("Pattern & Detail", isExpanded:$model.wearDetailsExpanded) {
                FXSlider(name:"Dust Density",value:model.featureValue(\.wear.dust),range:0...1)
                FXSlider(name:"Dust Size",value:model.featureValue(\.wear.size),range:0.3...4,suffix:"×",multiplier:1,decimals:1)
                FXSlider(name:"Scratch Density",value:model.featureValue(\.wear.scratches),range:0...1)
                FXSlider(name:"Scratch Width",value:model.featureValue(\.wear.width),range:0.3...4,suffix:"×",multiplier:1,decimals:1)
                FXSlider(name:"Scratch Length",value:model.featureValue(\.wear.length),range:0.02...1)
                FXSlider(name:"Scratch Angle",value:model.featureValue(\.wear.angle),range:-90...90,suffix:"°",multiplier:1)
                Picker("Distribution",selection:model.featureValue(\.wear.distribution)) {
                    Text("Evenly Scattered").tag(0);Text("Near Edges").tag(1);Text("Clusters").tag(2)
                }
                Picker("Marks",selection:model.featureValue(\.wear.tone)) {
                    Text("Dark").tag(0);Text("Light").tag(1);Text("Mixed").tag(2)
                }
                Toggle("Vary Pattern per Photo",isOn:model.featureValue(\.wear.perImage))
                Button("New Dust & Scratch Pattern") {
                    model.settings.version=12
                    model.settings.wear.seed=(model.settings.wear.seed+Int.random(in:1...999998))%1000000
                    model.undoManager?.setActionName("New Dust & Scratch Pattern")
                }
            }
            .accessibilityAction(named:Text("Toggle Pattern Details")) { model.wearDetailsExpanded.toggle() }
            Text("The pattern is saved with your look. Vary per Photo gives each original or virtual copy a repeatable pattern, including after batch recovery. Marks stay inside the photograph.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FXOpticsControls: View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        Group {
            FXInspectorGroup(effect: .lens) {
                Picker("Blur Type",selection:Binding(get:{model.settings.optics.mode},set:{ mode in
                    var settings=model.settings;settings.version=12;settings.optics.mode=mode
                    if mode != 0 && settings.optics.amount==0 { settings.optics.amount=0.65 }
                    model.settings=settings
                })) {
                    Text("Off").tag(0);Text("Soft Focus").tag(1);Text("Radial Spin").tag(2)
                    Text("Radial Zoom").tag(3);Text("Bokeh").tag(4);Text("Vintage Swirl").tag(5)
                }
                Menu("Lens Starting Looks") {
                    ForEach(0..<3,id:\.self) { look in
                        Button(["Helios 44-2 Inspired","Dreamy Swirl","Vintage Portrait"][look]) {
                            model.settings=FXLensCharacterSettings.apply(look,to:model.settings)
                            model.undoManager?.setActionName("Lens Starting Look")
                        }
                    }
                }.help("Changes lens blur and focus size. Keeps your focus position, colour grade, prism, motion and frames.")
                FXSlider(name:"Blend",value:model.featureValue(\.optics.amount),range:0...1,context:"Lens")
                    .disabled(model.settings.optics.mode==0)
                FXSlider(name:"Blur Size",value:model.featureValue(\.optics.radius),range:0.001...0.045,decimals:2)
                    .disabled(model.settings.optics.mode==0)
                if model.settings.optics.mode==4 {
                    Picker("Aperture",selection:model.featureValue(\.optics.shape)) {
                        Text("Round").tag(0);Text("6 Blades").tag(1);Text("8 Blades").tag(2)
                        Text("Anamorphic Oval").tag(3);Text("Ring").tag(4)
                    }
                    FXSlider(name:"Aperture Rotation",value:model.featureValue(\.optics.rotation),range:-180...180,suffix:"°",multiplier:1)
                    FXSlider(name:"Anamorphic Stretch",value:model.featureValue(\.optics.anamorphic),range:0.5...2.5,suffix:"×",multiplier:1,decimals:2)
                    FXSlider(name:"Swirl",value:model.featureValue(\.optics.swirl),range:0...1)
                    FXSlider(name:"Highlight Emphasis",value:model.featureValue(\.optics.highlights),range:0...1)
                }
                if model.settings.optics.mode==5 {
                    FXSlider(name:"Swirl",value:model.featureValue(\.optics.swirl),range:0...1,context:"Vintage Lens")
                    FXSlider(name:"Cat-Eye Bokeh",value:model.featureValue(\.lensCharacter.catEye),range:0...1)
                    FXSlider(name:"Edge Blur",value:model.featureValue(\.lensCharacter.edgeBlur),range:0...1)
                    FXSlider(name:"Highlight Emphasis",value:model.featureValue(\.optics.highlights),range:0...1)
                }
                Text(model.settings.optics.mode==5 ? "Vintage Swirl stretches existing background detail into tangential, cat-eye highlights. Helios 44-2 Inspired is an artistic approximation, not a measured lens profile. Background lights and foliage reveal the effect best." : "Spin blurs in arcs; Zoom stretches radially. Bokeh spreads existing detail through the selected aperture shape. Use subtle blur and a protected centre for an optical edge effect.").font(.caption).foregroundStyle(.secondary)
            }
            FXMotionControls()
            FXPrismControls()
            FXInspectorGroup("Focus Area", onCollapse: { model.placingFocus = false }) {
                FXSlider(name:"Sharp Centre",value:model.featureValue(\.optics.focus),range:0...1)
                FXSlider(name:"Transition",value:model.featureValue(\.optics.feather),range:0.02...1,context:"Lens")
                FXSlider(name:"Focus Shape",value:model.featureValue(\.lensCharacter.focusAspect),range:0.4...2.5,suffix:"×",multiplier:1,decimals:2)
                FXSlider(name:"Horizontal",value:model.featureValue(\.optics.x),range:0...1,context:"Focus Centre")
                FXSlider(name:"Vertical",value:model.featureValue(\.optics.y),range:0...1,context:"Focus Centre")
                Toggle("Place Focus Centre",isOn:Binding(get:{model.placingFocus},set:{ value in
                    model.placingFocus=value;model.pickingLight=false;model.maskOverlayTarget=nil
                    if value {model.detailPreview=false;model.showOriginal=false;model.comparison=false}
                }))
                Text("Lens blur and shutter protection share this area. Focus Shape 1× is circular; higher values make a taller ellipse. Place it over the subject. Zero Sharp Centre protects nothing. For automatic foreground protection, use the Subject tab. Targeted subject-aware blur replaces this ellipse.").font(.caption).foregroundStyle(.secondary)
            }
            FXInspectorGroup(effect: .aberration) {
                FXSlider(name:"Colour Fringe",value:model.featureValue(\.optics.aberration),range:-1...1)
                Text("Separates red and blue gently toward the edges. Negative values reverse the direction; zero is neutral.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct FXLinkedLightControls: View {
    @EnvironmentObject var model:EditorModel
    var body:some View {
        FXInspectorGroup("Light Source", onCollapse: { model.pickingLight = false }) {
            Toggle("Follow Light Source",isOn:model.flareValue(\.linkedLight.enabled))
            Button(model.pickingLight ? "Cancel Light Selection" : "Pick Light Source") {
                model.pickingLight.toggle();model.placingFocus=false;model.maskOverlayTarget=nil
                model.detailPreview=false;model.showOriginal=false;model.comparison=false
            }
            if model.currentFlare.linkedLight.enabled || model.pickingLight {
                FXSlider(name:"Source Horizontal",value:model.flareValue(\.linkedLight.x),range:0...1)
                FXSlider(name:"Source Vertical",value:model.flareValue(\.linkedLight.y),range:0...1)
                FXSlider(name:"Brightness Response",value:model.flareValue(\.linkedLight.gain),range:0...2)
                FXSlider(name:"Light Threshold",value:model.flareValue(\.linkedLight.threshold),range:0...0.95)
                FXSlider(name:"Search Radius",value:model.flareValue(\.linkedLight.search),range:0.005...0.2,decimals:1)
                DisclosureGroup("Fine Adjustment") {
                    FXSlider(name:"Horizontal Offset",value:model.flareValue(\.linkedLight.offsetX),range:-0.25...0.25)
                    FXSlider(name:"Vertical Offset",value:model.flareValue(\.linkedLight.offsetY),range:-0.25...0.25)
                    FXSlider(name:"Direction Offset",value:model.flareValue(\.linkedLight.direction),range:-180...180,suffix:"°",multiplier:1)
                }
            }
            Text("Click a bright area in Fit view. The flare follows nearby highlights, points toward the image centre, and responds to source brightness. Fine Adjustment offsets it manually. Without qualifying highlights the linked flare fades out. In a batch, each photo is sampled near the same relative point.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
