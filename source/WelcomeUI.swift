import SwiftUI
import AppKit

struct FXWelcomeView:View {
    @ObservedObject var model:EditorModel
    private func row(_ symbol:String,_ title:String,_ text:String)->some View {
        HStack(alignment:.top,spacing:16) {
            Image(systemName:symbol).font(.title2).foregroundStyle(Color.accentColor)
                .frame(width:30).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func close() {
        UserDefaults.standard.set(model.welcomeEveryLaunch,forKey:"Dunkelkammer.ShowWelcome")
        model.welcomePresented=false
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:16) {
                Image(nsImage:NSApp.applicationIconImage ?? NSImage()).resizable().frame(width:72,height:72)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:5) {
                    Text("Analogue Atelier").font(.system(size:29,weight:.semibold))
                    Text("Film, light & frames").font(.title3).foregroundStyle(.secondary)
                }
                Spacer()
                Text("DEMO 0.17").font(.caption.weight(.semibold)).padding(.horizontal,10).padding(.vertical,6)
                    .background(Color.accentColor.opacity(0.12),in:Capsule())
            }
            Divider()
            VStack(alignment:.leading,spacing:16) {
                if model.welcomePage==0 {
                    Text("Welcome to Analogue Atelier.").font(.title2.weight(.semibold))
                    row("sparkles","A creative finishing demo","Explore film colour, halation, bloom, optical effects and frames. This is a pre-release demo for testing and feedback.")
                    row("photo.on.rectangle.angled","Your original stays yours","Apply creates a new, full-resolution 16-bit TIFF. Keep the original and the settings file beside your result for re-editing.")
                    row("checkmark.seal","Try the complete workflow","No watermark, expiry or export limit. Processing and subject detection happen on your Mac; photos are not uploaded.")
                } else if model.welcomePage==1 {
                    Text("From Lightroom, and back.").font(.title2.weight(.semibold))
                    row("1.circle","Start with your Lightroom edit","Adjust RAW exposure and white balance first. Select photos, then choose Plug-in Extras → Finish Selected Photos to add a finish.")
                    row("2.circle","Build and compare your look","Set Finish Amount above the tabs to blend your look. Open an effect and switch it off to compare; settings and frames stay intact. Save alternatives with Snapshots.")
                    row("3.circle","Apply, then export in Lightroom","Apply returns new TIFFs to your results collection and selects them. Lightroom’s Export button controls format, size and destination.")
                } else {
                    Text("Keep your subject in focus.").font(.title2.weight(.semibold))
                    row("person.crop.rectangle","Select the subject","Open Subject and choose Detect Subject. Turn on Show Subject Mask to inspect the pink selection.")
                    row("paintbrush.pointed","Refine the edges","Paint Add or Subtract in Fit view. Edge Feather softens the transition. ⌘Z undoes a stroke.")
                    row("camera.filters","Choose where effects appear","Set Lens Character or Slow Shutter to Background, then enable a lens or motion effect in Lens. The same selection can target glow, colour and flares.")
                    Text("Automatic selection needs macOS 14+. Each batch photo gets its own detection. Check difficult edges before exporting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            Divider()
            HStack {
                Toggle("Show on launch",isOn:$model.welcomeEveryLaunch).font(.callout)
                Spacer()
                Text("\(model.welcomePage+1) of 3").font(.caption).foregroundStyle(.secondary)
                if model.welcomePage>0 {Button("Back"){model.welcomePage-=1}}
                if model.welcomePage<2 {
                    Button("Skip Tour",action:close)
                    Button(model.welcomePage==0 ? "Quick Tour":"Next"){model.welcomePage+=1}
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Start Editing",action:close).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
            Text("Reopen this tour anytime from Help → Welcome & Quick Tour.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width:620,height:510)
    }
}
