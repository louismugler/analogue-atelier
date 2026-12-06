import AppKit
import SwiftUI

struct FXMaskControls: View {
    @EnvironmentObject var model: EditorModel
    @Binding var mask: FXMask
    let target: Int
    let context: String

    private var expanded: Binding<Bool> {
        Binding(get: { model.expandedMasks.contains(target) }, set: { expanded in
            if expanded {
                model.expandedMasks.insert(target)
            } else {
                model.expandedMasks.remove(target)
                if model.maskOverlayTarget == target { model.maskOverlayTarget = nil }
            }
        })
    }

    var body: some View {
        DisclosureGroup("Local Mask", isExpanded: expanded) {
            Picker("Area", selection: $mask.shape) {
                Text("Entire Image").tag(0)
                Text("Radial").tag(1)
                Text("Linear").tag(2)
            }.accessibilityLabel("\(context) Mask Area")
            if mask.shape != 0 {
                Toggle("Show Mask", isOn: Binding(get: { model.maskOverlayTarget == target }, set: {
                    model.maskOverlayTarget = $0 ? target : nil
                })).accessibilityLabel("Show \(context) Mask")
                FXSlider(name:"Horizontal",value:$mask.x,range:0...1,context:"\(context) Mask")
                FXSlider(name:"Vertical",value:$mask.y,range:0...1,context:"\(context) Mask")
                FXSlider(name:mask.shape == 1 ? "Width" : "Transition Width",value:$mask.radiusX,range:0.02...1,context:"\(context) Mask")
                if mask.shape == 1 {
                    FXSlider(name:"Height",value:$mask.radiusY,range:0.02...1,context:"\(context) Mask")
                    FXSlider(name:"Feather",value:$mask.feather,range:0...1,context:"\(context) Mask")
                } else {
                    FXSlider(name:"Angle",value:$mask.angle,range:-180...180,suffix:"°",multiplier:1,context:"\(context) Mask")
                }
                Toggle("Invert Mask",isOn:$mask.inverted).accessibilityLabel("Invert \(context) Mask")
                Text("Pink shows where the effect applies. Drag in the Fit preview to move the mask; use these controls at 100%.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.accessibilityAction(named:Text("Toggle \(context) Mask Controls")) {
            expanded.wrappedValue.toggle()
        }
    }
}

struct FXNegativeControls: View {
    @EnvironmentObject var model: EditorModel
    var body: some View {
        FXInspectorGroup(effect: .negativePrint) {
            Picker("Negative",selection:model.featureValue(\.negativeLook)) {
                Text("None").tag(0);Text("Warm Negative").tag(1)
                Text("Cool Negative").tag(2);Text("Silver Negative").tag(3)
            }
            if model.settings.negativeLook != 0 {
                FXSlider(name:"Negative Amount",value:model.featureValue(\.negativeAmount),range:0...1)
            }
            Picker("Print Paper",selection:model.featureValue(\.paperLook)) {
                Text("None").tag(0);Text("Warm Fibre").tag(1)
                Text("Cool Gloss").tag(2);Text("Soft Matte").tag(3)
            }
            if model.settings.paperLook != 0 {
                FXSlider(name:"Paper Amount",value:model.featureValue(\.paperAmount),range:0...1)
            }
            DisclosureGroup("Printer Lights") {
                FXSlider(name:"Cyan",value:model.featureValue(\.printerCyan),range:-1...1,suffix:" EV",multiplier:1,decimals:2)
                FXSlider(name:"Magenta",value:model.featureValue(\.printerMagenta),range:-1...1,suffix:" EV",multiplier:1,decimals:2)
                FXSlider(name:"Yellow",value:model.featureValue(\.printerYellow),range:-1...1,suffix:" EV",multiplier:1,decimals:2)
                Text("Positive values remove red, green or blue light. Equal amounts change exposure without a colour cast.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text("Original photographic looks with separate negative and paper stages. These are creative interpretations, not calibrated film-stock profiles. Film Color Blend and its mask apply to this section too.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FXScanControls: View {
    @EnvironmentObject var model: EditorModel
    var body: some View {
        FXInspectorGroup("Scanned Film") {
            Button(model.settings.borderScan == nil ? "Import Border Scan…" : "Replace Border Scan…",action:model.importBorder)
            if model.settings.frameStyle == 11, let scan=model.settings.borderScan {
                Text(scan.name).lineLimit(2).textSelection(.enabled)
                Text("\(scan.width) × \(scan.height) · Embedded in your preset")
                    .font(.callout).foregroundStyle(.secondary)
                Picker("Opening",selection:model.featureValue(\.scanUsesAlpha)) {
                    Text("Use Transparency").tag(true)
                    Text("Cut Rectangular Opening").tag(false)
                }
                Button("Rotate Border 90°") {
                    var s=model.settings
                    s.scanRotation=(s.scanRotation+1)%4
                    let l=s.scanLeft,r=s.scanRight,t=s.scanTop,b=s.scanBottom
                    s.scanLeft=b;s.scanRight=t;s.scanTop=l;s.scanBottom=r
                    model.settings=s
                }
                FXSlider(name:"Left Inset",value:model.featureValue(\.scanLeft),range:0...0.45,decimals:1)
                FXSlider(name:"Right Inset",value:model.featureValue(\.scanRight),range:0...0.45,decimals:1)
                FXSlider(name:"Top Inset",value:model.featureValue(\.scanTop),range:0...0.45,decimals:1)
                FXSlider(name:"Bottom Inset",value:model.featureValue(\.scanBottom),range:0...0.45,decimals:1)
            }
            Text("Import your own PNG, TIFF or JPEG. A transparent central opening is detected automatically. For an opaque scan, set the four insets to cut out its centre. The complete photo fits within the opening without resampling; any remaining space uses the border colour. An irregular scan edge can overlap the photograph.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A native scroll view preserves pan while the rendered image updates. The image
/// dimensions are in backing pixels: one image pixel maps to one screen pixel.
final class FXPixelScrollView: NSScrollView {
    let picture=FXComparisonImageView()
    private let canvas=NSView()
    var pixelSize=NSSize.zero
    var displayScale:CGFloat=2
    private var previousSize=NSSize.zero
    private var needsInitialCenter=true

    override init(frame: NSRect) {
        super.init(frame:frame)
        hasHorizontalScroller=true;hasVerticalScroller=true
        autohidesScrollers=true;drawsBackground=false
        picture.imageScaling = .scaleAxesIndependently
        canvas.addSubview(picture);documentView=canvas
        setAccessibilityLabel("100 percent photo detail; scroll to pan")
        contentView.postsBoundsChangedNotifications=true
        NotificationCenter.default.addObserver(self,selector:#selector(scrolled),name:NSView.boundsDidChangeNotification,object:contentView)
    }
    @objc private func scrolled() { picture.needsDisplay=true }
    deinit { NotificationCenter.default.removeObserver(self) }
    required init?(coder:NSCoder) { fatalError("Not used") }

    override func layout() {
        super.layout()
        let visible=contentView.bounds
        guard visible.width>0,visible.height>0 else { return }
        let size=NSSize(width:pixelSize.width/max(1,displayScale),height:pixelSize.height/max(1,displayScale))
        let old=canvas.bounds.size
        let center=NSPoint(x:old.width>0 ? visible.midX/old.width:0.5,y:old.height>0 ? visible.midY/old.height:0.5)
        let extent=NSSize(width:max(size.width,visible.width),height:max(size.height,visible.height))
        canvas.setFrameSize(extent)
        picture.frame=NSRect(x:(extent.width-size.width)/2,y:(extent.height-size.height)/2,width:size.width,height:size.height)
        if needsInitialCenter || previousSize != size {
            let x=(needsInitialCenter ? 0.5:center.x)*extent.width-visible.width/2
            let y=(needsInitialCenter ? 0.5:center.y)*extent.height-visible.height/2
            contentView.scroll(to:NSPoint(x:max(0,min(extent.width-visible.width,x)),y:max(0,min(extent.height-visible.height,y))))
            reflectScrolledClipView(contentView)
            needsInitialCenter=false;previousSize=size
        }
    }
}

struct FXDetailPreview: NSViewRepresentable {
    let image:NSImage
    let before:NSImage?
    @Binding var position:Double
    let displayScale:CGFloat
    func makeNSView(context:Context) -> FXPixelScrollView { FXPixelScrollView(frame:.zero) }
    func updateNSView(_ view:FXPixelScrollView,context:Context) {
        view.picture.image=image;view.picture.beforeImage=before
        view.picture.fraction=position;view.picture.onChange={ position=$0 }
        view.pixelSize=image.size;view.displayScale=displayScale
        view.needsLayout=true
    }
}

struct FXComparisonPreview:NSViewRepresentable {
    let image:NSImage
    let before:NSImage
    @Binding var position:Double
    func makeNSView(context:Context)->FXComparisonImageView {
        let view=FXComparisonImageView();view.imageScaling = .scaleAxesIndependently
        return view
    }
    func updateNSView(_ view:FXComparisonImageView,context:Context) {
        view.image=image;view.beforeImage=before;view.fraction=position
        view.onChange={ position=$0 }
    }
}
