import AppKit
import SwiftUI

struct FXFlareStylePicker: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        Picker("Flare Style",selection:Binding(get:{model.currentFlare.style},set:{model.chooseStyle($0)})) {
            ForEach(FXFlareCatalog.styles) { Text($0.name).tag($0.id) }
        }.help(FXFlareCatalog.style(model.currentFlare.style).detail)
    }
}

struct FXFlarePreviewView: View {
    @ObservedObject var model: EditorModel
    var expanded=false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if expanded {
                HStack {
                    Button { model.stepFlare(-1) } label: { Image(systemName:"chevron.left") }
                        .help("Previous flare style").accessibilityLabel("Previous Flare")
                    FXFlareStylePicker(model:model).labelsHidden().frame(maxWidth:.infinity)
                    Button { model.stepFlare(1) } label: { Image(systemName:"chevron.right") }
                        .help("Next flare style").accessibilityLabel("Next Flare")
                }
            }
            Picker("Flare Preview Mode",selection:$model.flarePreviewReference) {
                Text("Style Sample").tag(true)
                Text("Current Settings").tag(false)
            }.pickerStyle(.segmented).labelsHidden()
            ZStack {
                Color.black
                if let image=model.flarePreviewImage {
                    Image(nsImage:image).resizable().aspectRatio(contentMode:.fit)
                        .opacity(model.flarePreviewBusy ? 0.45:1)
                        .accessibilityLabel("\(FXFlareCatalog.style(model.currentFlare.style).name) flare on black")
                }
                if model.flarePreviewBusy {
                    ProgressView().controlSize(.small).colorScheme(.dark)
                        .accessibilityLabel("Updating flare preview")
                } else if let error=model.flarePreviewError {
                    Text(error).font(.caption).foregroundStyle(.white).multilineTextAlignment(.center).padding(12)
                } else if model.flarePreviewIsDark {
                    Text(!model.currentFlare.primaryFlareEnabled ? "Selected layer is hidden" : model.currentFlare.linkedLight.enabled ? "No qualifying light source" : "Flare intensity is zero")
                        .font(.caption).foregroundStyle(.white.opacity(0.75)).padding(12)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:expanded ? .infinity:158)
            .frame(height:expanded ? nil:158)
            .clipShape(RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color.primary.opacity(0.12),lineWidth:1))
            Text(model.flarePreviewReference
                 ? "Selected style at fixed position and brightness, without its mask. Size, colour, rotation and detail follow your controls."
                 : "Selected layer only, with its position, brightness, mask and visibility.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if expanded {
                Text(FXFlareCatalog.style(model.currentFlare.style).detail)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                Button { model.presentFlarePanel?() } label: {
                    Label("Open Preview Window",systemImage:"macwindow")
                }.help("Keep a separate flare preview beside your photograph (⌥⌘P)")
            }
        }.disabled(model.busy)
    }
}

final class FXFlarePreviewPanelController: NSWindowController, NSWindowDelegate {
    private let editHistory: UndoManager?
    init(model:EditorModel) {
        editHistory=model.undoManager
        let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:520,height:405),
                          styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
        panel.title="Flare Preview"
        panel.isReleasedWhenClosed=false
        panel.isFloatingPanel=true;panel.hidesOnDeactivate=true
        panel.collectionBehavior=[.fullScreenAuxiliary]
        panel.minSize=NSSize(width:380,height:320)
        let hosting=NSHostingView(rootView:FXFlarePreviewView(model:model,expanded:true).padding(16))
        // The preview fits the utility window; changing images must not resize it
        // to the SwiftUI image's unconstrained intrinsic height.
        hosting.sizingOptions=[]
        panel.contentView=hosting
        panel.setContentSize(NSSize(width:520,height:405))
        super.init(window:panel)
        panel.delegate=self
        if let owner=model.window {
            panel.setFrameOrigin(NSPoint(x:owner.frame.minX+35,y:owner.frame.maxY-panel.frame.height-95))
        } else { panel.center() }
        panel.setFrameAutosaveName("Dunkelkammer.FlarePreview")
        if let visible=(model.window?.screen ?? NSScreen.main)?.visibleFrame,
           panel.frame.height>visible.height || panel.frame.width>visible.width {
            panel.setContentSize(NSSize(width:520,height:405))
            panel.center()
        }
    }
    func windowWillReturnUndoManager(_ window:NSWindow) -> UndoManager? { editHistory }
    required init?(coder:NSCoder) { fatalError("init(coder:) is not supported") }
}
