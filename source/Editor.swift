import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Combine

final class EditorModel: ObservableObject {
    @Published var settings = FXSettings() {
        didSet {
            guard settings != oldValue else { return }
            if adoptingSubjectMask {saveDraftSoon();return}
            let previous = oldValue
            if !settings.subject.enabled {subjectBrush=false;subjectStroke=[]}
            undoManager?.registerUndo(withTarget: self) { $0.settings = previous }
            undoManager?.setActionName("Effect Adjustment")
            if selectedFlareID != "primary" && !settings.flareLayers.contains(where:{$0.id==selectedFlareID}) {selectedFlareID="primary"}
            if settings.withoutSnapshots != oldValue.withoutSnapshots {
                requestPreview();requestFlarePreview()
            }
            saveDraftSoon()
        }
    }
    @Published var welcomePresented=false
    @Published var welcomePage=0
    @Published var welcomeEveryLaunch=UserDefaults.standard.object(forKey:"Dunkelkammer.ShowWelcome") as? Bool ?? true
    @Published var showSubjectMask=false {didSet {requestPreview()}}
    @Published var subjectBrush=false
    @Published var subjectErase=false
    @Published var subjectBrushRadius=0.025
    @Published var subjectStroke=[FXPathPoint]()
    @Published var subjectKeyboardExpanded=false
    @Published var subjectStampX=0.5
    @Published var subjectStampY=0.5
    @Published var subjectProblem:String?
    var subjectForceDetection=false
    private var adoptingSubjectMask=false
    var subjectSource:CIImage {FXEngine.frameSource(image,settings:settings)}
    var subjectInputIdentity:String {renderIdentity}
    @Published var snapshotDraftName=""
    @Published var shutterStroke=[FXPathPoint]()
    @Published var snapshotsPresented=false
    @Published var snapshotImages=[String:NSImage]()
    @Published var snapshotBusy=false
    var snapshotRevision=0
    @Published var selectedFlareID="primary" {didSet {
        pickingLight=false;maskOverlayTarget=nil;requestPreview();requestFlarePreview(force:true)
    }}
    @Published private(set) var batchPhotos = [FXBatchPhoto]()
    @Published private(set) var batchSelection = 0
    @Published private(set) var batchThumbnails = [Int:NSImage]()
    @Published private(set) var batchLoading = false
    private var batchLoadRevision = 0
    @Published var preview: NSImage?
    @Published var before: NSImage?
    @Published var alignedBefore: NSImage?
    @Published var comparison = false { didSet { if comparison { showOriginal=false } } }
    @Published var comparisonPosition = 0.5
    @Published var detailPreview = false { didSet { requestPreview() } }
    @Published var showClipping = false { didSet { requestPreview() } }
    @Published var expandedMasks=Set<Int>()
    @Published var maskOverlayTarget: Int? { didSet { requestPreview() } }
    @Published var previewIsDetail = false
    @Published var displayScale: CGFloat = 2
    @Published var showOriginal = false { didSet { if showOriginal { comparison=false } } }
    @Published var resolvedFlare = CGPoint(x:0.76,y:0.24)
    @Published var flarePreviewImage: NSImage?
    @Published var flarePreviewBusy = false
    @Published var flarePreviewError: String?
    @Published var flarePreviewIsDark = false
    @Published var flarePreviewReference = true { didSet { requestFlarePreview() } }
    var presentFlarePanel: (() -> Void)?
    private let flareQueue = DispatchQueue(label:"Dunkelkammer.flareSample",qos:.userInitiated)
    private var flarePending: DispatchWorkItem?
    private var flareRevision = 0
    private var flareLastSettings: FXSettings?
    private var flareLastReference: Bool?
    @Published var wearDetailsExpanded = false
    @Published var prismDetailsExpanded = false
    @Published var motionDetailsExpanded = false
    @Published var pickingLight = false
    @Published var placingFocus = false
    @Published var showGuide = true
    @Published var expandedGroups: Set<String> = ["Film Color", "Grain", "Lens Flares", "Lens Character"]
    @Published var section = 0 { didSet { pickingLight=false; placingFocus=false;maskOverlayTarget=nil;subjectBrush=false;subjectStroke=[] } }
    @Published var inspectorVisible = true
    @Published var busy = false
    @Published var previewBusy = false
    @Published var status = ""
    @Published var errorMessage: String?
    @Published var title = "Demo landscape"
    let engine: FXEngine
    let job: FXJob?
    weak var window: NSWindow?
    var undoManager: UndoManager?
    private(set) var adjusting = false
    private var image: CIImage
    var small: CIImage
    private var input: URL?
    let queue = DispatchQueue(label: "PrismFX.render", qos: .userInitiated)
    private var pending: DispatchWorkItem?
    private var revision = 0
    private var draftStore: FXDraftStore?
    private var recoverable: FXDraft?
    private var recoveryPending = false
    private var recoveryReady = false
    private var completedSettings: FXSettings?
    var finished = false
    private var originalIdentity: String { activeBatchPhoto?.original ?? job?.original ?? input?.path ?? "Dunkelkammer demo" }
    private var activeBatchPhoto: FXBatchPhoto? { batchPhotos.indices.contains(batchSelection) ? batchPhotos[batchSelection] : nil }
    var renderIdentity: String { activeBatchPhoto?.originalUUID ?? job?.originalUUID ?? originalIdentity }
    private var batchStatus: String { "Shared look · Photo \(batchSelection+1) of \(batchPhotos.count) · \(title)" }
    private var draft: FXDraft { FXDraft(original:isBatch ? (job?.original ?? originalIdentity) : originalIdentity,originalUUID:job?.originalUUID,settings:settings) }

    var isDemo: Bool { input == nil }
    var isFinish: Bool { job?.sourceMode == .finish }
    var isBatch: Bool { job?.batchSettings != nil }
    var batchLabel: String { "\(job?.batchCount ?? "Selected") \(job?.batchCount == "1" ? "Photo" : "Photos")" }
    var applyTitle: String { isBatch ? "\(isFinish ? "Finish" : "Process") \(batchLabel)" : job == nil ? "Save TIFF…" : "Apply" }
    var dimensions: String { "\(Int(image.extent.width)) × \(Int(image.extent.height))" }
    var placementRect: CGRect {
        let layout = FXEngine.frameLayout(bounds:small.extent,settings:settings)
        return CGRect(x:layout.photo.minX/layout.canvas.width,y:1-layout.photo.maxY/layout.canvas.height,
                      width:layout.photo.width/layout.canvas.width,height:layout.photo.height/layout.canvas.height)
    }

    init(job: FXJob?, initialInput: URL? = nil) throws {
        let renderer = try FXEngine()
        engine = renderer
        self.job = job
        input = job.map { URL(fileURLWithPath: $0.input) } ?? initialInput
        if let input, job != nil { _ = try FXSourceQuality.inspect(input, requireLightroomTIFF: true) }
        image = try input.map { try renderer.load($0) } ?? FXEngine.demo()
        small = engine.previewSource(image)
        before = try engine.display(small)
        if let input { title = input.lastPathComponent }
        status = job == nil ? "Ready" : "16-bit source from Lightroom · Full-resolution export"
        if let path=job?.settingsPath { settings=try FXWorkflow.settings(at:path) }
        if let path=job?.batchPhotosPath {
            batchPhotos=try JSONDecoder().decode([FXBatchPhoto].self,from:Data(contentsOf:URL(fileURLWithPath:path)))
            guard let first=batchPhotos.first,first.input==job?.input else {throw FXError.message("The batch filmstrip does not match the preview source.")}
            title=URL(fileURLWithPath:first.original).lastPathComponent
            status=batchStatus
        } else if isBatch { status="Shared look · Previewing the first photo · \(batchLabel) in batch" }
        else if job?.settingsPath != nil { status="Re-editing original · Saved look restored · Creates a new version" }
        if isFinish {
            section=1
            status=isBatch ? "Finishing pass · Previewing the first of \(batchLabel) · 16-bit source" : "Re-editing finish · Saved base and finish restored · Creates a new version"
        }
        if !batchPhotos.isEmpty { status=batchStatus; loadBatchThumbnails() }
        try configureRecovery()
        requestPreview()
        requestFlarePreview(force:true)
    }

    private func configureRecovery() throws {
        recoveryReady=false;completedSettings=nil
        let url=try job?.recoveryPath.map { URL(fileURLWithPath:$0) } ?? FXDraftStore.standalone(originalIdentity)
        draftStore=FXDraftStore(url:url)
        recoverable=try draftStore?.read(original:originalIdentity,uuid:job?.originalUUID)
        recoveryPending=recoverable != nil
        recoveryReady = !recoveryPending
    }

    func offerRecovery() {
        guard let saved=recoverable, let window else { return }
        let alert=NSAlert()
        alert.messageText="Recover Unfinished Edit?"
        alert.informativeText="Your adjustments from \(saved.updated.formatted(date:.abbreviated,time:.shortened)) are available for this photograph."
        alert.addButton(withTitle:"Recover")
        alert.addButton(withTitle:"Start Fresh")
        alert.addButton(withTitle:"Later")
        alert.beginSheetModal(for:window) { [weak self] answer in
            guard let self else { return }
            if answer == .alertThirdButtonReturn { NSApp.terminate(nil);return }
            do {
                if answer == .alertSecondButtonReturn { try self.draftStore?.clear() }
                self.recoverable=nil;self.recoveryPending=false;self.recoveryReady=true
                if answer == .alertFirstButtonReturn {
                    self.settings=saved.settings;self.undoManager?.removeAllActions()
                    self.status="Unfinished edit recovered · Full-resolution source"
                } else { self.status="Fresh edit · Recovery saves automatically" }
            } catch { self.errorMessage=error.localizedDescription }
        }
    }

    private func saveDraftSoon() {
        guard recoveryReady, !finished, settings != completedSettings else { return }
        draftStore?.schedule(draft) { [weak self] error in
            self?.errorMessage="Your recovery copy could not be saved: " + error.localizedDescription
        }
    }

    func prepareToClose() -> Bool {
        guard !busy else { return false }
        guard !finished, recoveryReady, settings != completedSettings else { return true }
        window?.makeFirstResponder(nil)
        do { try draftStore?.flush(draft);return true }
        catch { errorMessage="Your edits could not be saved for recovery: " + error.localizedDescription;return false }
    }

    func beginAdjustment() {
        guard !adjusting else { return }
        adjusting = true
        undoManager?.beginUndoGrouping()
    }

    func endAdjustment() {
        guard adjusting else { return }
        undoManager?.endUndoGrouping()
        adjusting = false
    }

    private func present(_ panel: NSSavePanel, completion: @escaping (URL) -> Void) {
        if let window {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { completion(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url { completion(url) }
    }

    func requestPreview() {
        guard !busy, !batchLoading else { return }
        pending?.cancel()
        revision += 1
        let generation = revision, detail = detailPreview, source = detailPreview ? image : small, requested = settings
        let fullSource=image, subjectOverlay=showSubjectMask, forceSubject=subjectForceDetection
        subjectForceDetection=false
        let clipping = showClipping, maskTarget = maskOverlayTarget
        let renderIdentity = self.renderIdentity
        let analysisSource = FXEngine.frameSource(small,settings:requested), selectedLight = currentFlare
        previewBusy = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let params=try self.engine.subjects.prepare(requested,source:fullSource,identity:renderIdentity,engine:self.engine,force:forceSubject,includeBypassed:subjectOverlay)
                let linked=try self.engine.optical.resolveLight(analysisSource,settings:selectedLight,engine:self.engine)
                let edited = try self.engine.render(source, settings: params, identity:renderIdentity)
                let masks = [params.colorMask,params.bloomMask,params.halationMask,selectedLight.flareMask]
                let mask = maskTarget.flatMap { (0...3).contains($0) ? masks[$0] : nil }
                let layout = FXEngine.frameLayout(bounds:source.extent,settings:params)
                let displayImage=try self.engine.features.preview(edited,clipping:clipping,mask:mask,photo:layout.photo)
                let rendered = try self.engine.display(subjectOverlay ? self.engine.subjects.overlay(displayImage,settings:params.subject,photo:layout.photo):displayImage)
                let originalSource=FXEngine.frameSource(source,settings:params)
                let original = try self.engine.display(self.engine.features.preview(originalSource,clipping:clipping,mask:nil,photo:originalSource.extent))
                let aligned = try self.engine.display(self.engine.features.preview(self.engine.frame(source,settings:params),clipping:clipping,mask:nil,photo:layout.photo))
                DispatchQueue.main.async {
                    guard generation == self.revision else { return }
                    if self.settings.subject != params.subject {
                        self.adoptingSubjectMask=true
                        self.settings.subject=params.subject
                        self.adoptingSubjectMask=false
                    }
                    self.subjectProblem=nil
                    self.resolvedFlare=CGPoint(x:linked.x,y:linked.y)
                    self.preview = rendered; self.before = original; self.alignedBefore = aligned
                    self.previewIsDetail = detail; self.previewBusy = false
                }
            } catch {
                DispatchQueue.main.async {
                    guard generation == self.revision else { return }
                    if requested.subject.enabled {self.subjectProblem=error.localizedDescription}
                    else {self.subjectProblem=nil;self.errorMessage=error.localizedDescription}
                    self.previewBusy = false
                }
            }
        }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.065, execute: work)
    }

    func featureValue<T>(_ path: WritableKeyPath<FXSettings,T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath:path] }, set: {
            var s=self.settings; s.version=12; s[keyPath:path]=$0; self.settings=s
        })
    }

    func importBorder() {
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.png,.tiff,.jpeg]
        panel.allowsMultipleSelection=false
        panel.message="Choose a film border scan. PNG or TIFF can include a transparent opening."
        present(panel) { [weak self] url in
            guard let self else { return }
            self.busy=true; self.pending?.cancel(); self.revision+=1; self.previewBusy=false
            self.status="Reading border scan…"
            self.queue.async {
                do {
                    let scan=try FXBorderScan.read(url)
                    let opening=try self.engine.features.opening(scan,engine:self.engine)
                    DispatchQueue.main.async {
                        var s=self.settings; s.version=12; s.borderScan=scan; s.frameStyle=11; s.scanRotation=0
                        s.scanLeft=opening?.0 ?? 0.1; s.scanRight=opening?.1 ?? 0.1
                        s.scanTop=opening?.2 ?? 0.1; s.scanBottom=opening?.3 ?? 0.1
                        s.scanUsesAlpha=opening != nil
                        self.busy=false; self.settings=s
                        self.undoManager?.setActionName("Import Border Scan")
                        self.status=opening == nil ? "Border imported · Adjust the opening insets" : "Border imported · Transparent opening detected"
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.busy=false; self.status="Border could not be imported"
                        self.errorMessage=error.localizedDescription; self.requestPreview()
                    }
                }
            }
        }
    }

    func chooseStyle(_ style: Int) {
        guard FXFlareCatalog.styles.contains(where:{$0.id==style}), !busy else { return }
        var s = currentFlare
        let p = FXSettings.preset(style)
        s.version=12; s.style=style; s.warmth=p.warmth; s.ghosts=p.ghosts
        if s.intensity == 0 { s.intensity=p.intensity }
        updateFlare(s)
        undoManager?.setActionName("Change Flare Style")
    }

    func stepFlare(_ direction:Int) {
        let count=FXFlareCatalog.styles.count
        chooseStyle((currentFlare.style+direction+count)%count)
    }

    func requestFlarePreview(force:Bool=false) {
        let params=FXFlareCatalog.isolated(currentFlare),reference=flarePreviewReference
        guard force || params != flareLastSettings || reference != flareLastReference else { return }
        flareLastSettings=params;flareLastReference=reference
        flarePending?.cancel();flareRevision+=1
        let generation=flareRevision,source=FXEngine.frameSource(small,settings:settings)
        flarePreviewBusy=true;flarePreviewError=nil
        let work=DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let s=reference ? FXFlareCatalog.reference(params)
                    : try self.engine.optical.resolveLight(source,settings:params,engine:self.engine)
                let scale=720/max(source.extent.width,source.extent.height)
                let bounds=reference ? CGRect(x:0,y:0,width:720,height:440)
                    : CGRect(x:0,y:0,width:max(1,(source.extent.width*scale).rounded()),height:max(1,(source.extent.height*scale).rounded()))
                let sample=try self.engine.display(self.engine.flareSample(bounds:bounds,settings:s))
                DispatchQueue.main.async {
                    guard generation==self.flareRevision else { return }
                    self.flarePreviewImage=sample;self.flarePreviewIsDark=s.intensity==0 || !s.primaryFlareEnabled
                    self.flarePreviewBusy=false
                }
            } catch {
                DispatchQueue.main.async {
                    guard generation==self.flareRevision else { return }
                    self.flarePreviewImage=nil;self.flarePreviewError=error.localizedDescription
                    self.flarePreviewBusy=false
                }
            }
        }
        flarePending=work
        flareQueue.asyncAfter(deadline:.now()+0.045,execute:work)
    }

    private func loadBatchThumbnails() {
        let photos=batchPhotos
        queue.async { [weak self] in
            for (index,photo) in photos.enumerated() {
                guard let self else {return}
                let url=URL(fileURLWithPath:photo.input)
                guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
                      let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:160] as CFDictionary) else {continue}
                let thumb=NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
                DispatchQueue.main.async {self.batchThumbnails[index]=thumb}
            }
        }
    }

    func selectBatchPhoto(_ index:Int) {
        guard !busy,batchPhotos.indices.contains(index),index != batchSelection || batchLoading else {return}
        // Invalidate old preview callbacks before loading a different source.
        pending?.cancel();revision += 1;flarePending?.cancel();flareRevision += 1
        batchLoadRevision += 1
        let generation=batchLoadRevision,photo=batchPhotos[index]
        batchLoading=true;previewBusy=false;status="Loading photo \(index+1)…"
        queue.async { [weak self] in
            guard let self else {return}
            do {
                let url=URL(fileURLWithPath:photo.input)
                _ = try FXSourceQuality.inspect(url,requireLightroomTIFF:true)
                let next=try self.engine.load(url),small=self.engine.previewSource(next)
                let before=try self.engine.display(small)
                DispatchQueue.main.async {
                    guard generation==self.batchLoadRevision else {return}
                    self.image=next;self.small=small;self.input=url
                    self.batchSelection=index;self.title=URL(fileURLWithPath:photo.original).lastPathComponent
                    self.preview=nil;self.before=before;self.alignedBefore=nil;self.previewIsDetail=false
                    self.subjectProblem=nil;self.subjectStroke=[];self.shutterStroke=[]
                    self.snapshotRevision += 1;self.snapshotImages=[:]
                    self.batchLoading=false;self.status=self.batchStatus
                    self.requestPreview();self.requestFlarePreview(force:true)
                }
            } catch {
                DispatchQueue.main.async {
                    guard generation==self.batchLoadRevision else {return}
                    self.batchLoading=false;self.errorMessage=error.localizedDescription;self.status=self.batchStatus
                    self.requestPreview();self.requestFlarePreview(force:true)
                }
            }
        }
    }

    func openImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.tiff, .jpeg, .png]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a photo to preview. From Lightroom, use Plug-in Extras to include your RAW adjustments."
        present(panel) { [weak self] url in
          guard let self else { return }
          do {
            try self.replaceImage(url)
          } catch { self.errorMessage = error.localizedDescription }
        }
    }

    private func replaceImage(_ url: URL) throws {
            let next = try engine.load(url)
            let nextSmall = engine.previewSource(next)
            let nextBefore = try engine.display(nextSmall)
            guard prepareToClose() else { return }
            image = next; small = nextSmall; before = nextBefore; input = url
            title = url.lastPathComponent; preview = nil; requestPreview()
            requestFlarePreview(force:true)
            undoManager?.removeAllActions()
            status = "Ready"
            try configureRecovery();offerRecovery()
    }

    func loadSettings() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]
        panel.message = "Load an Analogue Atelier preset or the settings file saved beside a processed TIFF."
        present(panel) { [weak self] url in
          guard let self else { return }
          do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            if let recipe = try? decoder.decode(FXRecipe.self, from: data) {
                self.settings = try self.settings.loadingPreset(recipe.settings)
            } else { self.settings = try self.settings.loadingPreset(decoder.decode(FXSettings.self, from:data)) }
            self.undoManager?.setActionName("Load Preset")
            self.status = "Preset loaded"
          } catch { self.errorMessage = "Could not load settings: \(error.localizedDescription)" }
        }
    }

    func saveSettings() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "My Analogue Atelier preset.json"
        present(panel) { [weak self] url in
          guard let self else { return }
          do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(self.settings).write(to: url, options: .atomic)
            self.status = "Preset saved"
          } catch { self.errorMessage = error.localizedDescription }
        }
    }

    func apply() {
        guard !busy, !batchLoading, !previewBusy, subjectProblem == nil else { return }
        window?.makeFirstResponder(nil)
        if let job, let path=job.batchSettings {
            do {
                try FXWorkflow.writeSettings(settings,to:path)
                try "ok".write(toFile:job.response,atomically:true,encoding:.utf8)
                finished=true;try? draftStore?.clear();NSApp.terminate(nil)
            } catch { errorMessage=error.localizedDescription }
        } else if let job { render(to: URL(fileURLWithPath: job.output)) }
        else {
            let panel = NSSavePanel(); panel.allowedContentTypes = [.tiff]
            panel.nameFieldStringValue = (input?.deletingPathExtension().lastPathComponent ?? "Demo") + "-Analogue-Atelier.tif"
            panel.message = "Save a new 16-bit TIFF. Your source image remains unchanged."
            present(panel) { [weak self] selected in self?.render(to: selected) }
        }
    }

    private func render(to output: URL) {
        busy = true; pending?.cancel(); revision += 1; previewBusy = false
        status = "Rendering full resolution…"
        let source = image, sourceURL = input, params = settings
        let original = job?.original ?? input?.path ?? "Dunkelkammer demo"
        queue.async { [weak self] in
            guard let self else { return }
            do {
                if let path=self.job?.finalSettingsPath { try FXWorkflow.writeSettings(params,to:path) }
                try self.engine.save(source, input: sourceURL, output: output, settings: params, original: original, originalUUID:self.job?.originalUUID,artifactID:self.job?.artifactID,sourceMode:self.job?.sourceMode)
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "Saved \(output.lastPathComponent) · 16-bit TIFF"
                    self.completedSettings=params
                    try? self.draftStore?.clear()
                    if let job = self.job {
                        do {
                            try "ok".write(toFile: job.response, atomically: true, encoding: .utf8)
                            self.finished = true
                            NSApp.terminate(nil)
                        } catch {
                            self.errorMessage = "Your TIFF was saved at \(output.path), but Lightroom could not be notified. Close this window, then choose Resume Unfinished Work in Lightroom to finish adding it."
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false; self.status = "Export did not finish."
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func cancel() { guard !busy else { return }; NSApp.terminate(nil) }
}

struct FXSlider: View {
    @EnvironmentObject var model: EditorModel
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var suffix = "%"
    var multiplier = 100.0
    var decimals = 0
    var context = ""
    private var accessibleName: String { context.isEmpty ? name : "\(context) \(name)" }

    private var formatter: NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        f.usesGroupingSeparator = false
        f.minimum = NSNumber(value: range.lowerBound * multiplier)
        f.maximum = NSNumber(value: range.upperBound * multiplier)
        return f
    }
    private var numericValue: Binding<Double> {
        Binding(get: { value * multiplier }, set: { number in
            guard number.isFinite else { return }
            value = min(range.upperBound, max(range.lowerBound, number / multiplier))
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(name)
                Spacer(minLength: 8)
                TextField(name, value: numericValue, formatter: formatter)
                    .labelsHidden().textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing).monospacedDigit()
                    .frame(width: 65)
                    .accessibilityLabel("\(accessibleName) value")
                    .accessibilityHint("Enter a value in \(suffix == "%" ? "percent" : suffix).")
                Text(suffix.trimmingCharacters(in: .whitespaces))
                    .foregroundStyle(.secondary).frame(minWidth: 12, alignment: .leading)
                    .accessibilityHidden(true)
            }
            Slider(value: $value, in: range, onEditingChanged: { editing in
                if editing { model.beginAdjustment() } else { model.endAdjustment() }
            })
            .labelsHidden()
            .accessibilityLabel(accessibleName)
            .accessibilityValue((formatter.string(from: NSNumber(value: value * multiplier)) ?? "") + suffix)
        }.padding(.vertical, 3)
    }
}

struct EditorView: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                canvas.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                if model.inspectorVisible {
                    inspector.frame(minWidth: 310, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
                }
            }.disabled(model.batchLoading)
            if model.batchPhotos.count > 1 { Divider(); filmstrip }
            Divider()
            HStack(spacing: 12) {
                if model.busy || model.batchLoading || model.previewBusy {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(model.busy ? "Saving image" : "Updating preview")
                }
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 12)
                Button("Save & Close", action: model.cancel)
                    .keyboardShortcut(.cancelAction).disabled(model.busy)
                Button(model.applyTitle, action: model.apply)
                    .buttonStyle(.borderedProminent)
                    .help(model.isBatch ? "Apply this shared look to the batch in Lightroom (⌘S)" : model.job == nil ? "Save a new TIFF (⌘S)" : "Save a copy and return to Lightroom (⌘S)")
                    .disabled(model.busy || model.batchLoading || model.previewBusy || model.subjectProblem != nil || model.preview == nil)
            }.padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 760, minHeight: 490)
        .environmentObject(model)
        .sheet(isPresented:$model.snapshotsPresented) {FXSnapshotSheet(model:model)}
        .sheet(isPresented:$model.welcomePresented,onDismiss:{model.offerRecovery()}) {FXWelcomeView(model:model)}
        .alert("Unable to Complete the Action", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private var filmstrip: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text("\(model.batchPhotos.count) Photos · Shared Look").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(model.batchSelection+1) / \(model.batchPhotos.count)").font(.caption).monospacedDigit()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing:8) {
                    ForEach(model.batchPhotos.indices,id:\.self) { index in
                        Button {model.selectBatchPhoto(index)} label: {
                            VStack(spacing:4) {
                                ZStack {
                                    Color.black.opacity(0.3)
                                    if let thumbnail=model.batchThumbnails[index] {
                                        Image(nsImage:thumbnail).resizable().scaledToFit().padding(4)
                                    } else {Image(systemName:"photo").foregroundStyle(.secondary)}
                                }.frame(width:100,height:66)
                                Text(URL(fileURLWithPath:model.batchPhotos[index].original).lastPathComponent)
                                    .font(.caption2).lineLimit(1).truncationMode(.middle).frame(width:100)
                            }.padding(4)
                                .background(model.batchSelection==index ? Color.accentColor.opacity(0.2) : Color.clear)
                                .overlay(RoundedRectangle(cornerRadius:4).stroke(model.batchSelection==index ? Color.accentColor : Color.clear,lineWidth:2))
                        }.buttonStyle(.plain).disabled(model.busy)
                            .accessibilityLabel("Preview photo \(index+1): \(URL(fileURLWithPath:model.batchPhotos[index].original).lastPathComponent)")
                            .accessibilityValue(model.batchSelection==index ? "Selected" : "")
                            .help("Preview this photo with the shared batch look. Adjustments apply to all photos.")
                    }
                }.padding(2)
            }.frame(height:100)
        }.padding(.horizontal,16).padding(.vertical,8).background(Color(nsColor:.windowBackgroundColor))
    }

    private var canvas: some View {
        VStack(spacing: 0) {
            preview.padding(20)
            HStack {
                Text(model.comparison ? "Before / After" : model.showOriginal ? (model.isFinish ? "Before Finish" : "Original") : "Edited").font(.callout)
                Spacer()
                Toggle("Compare",isOn:$model.comparison).toggleStyle(.button)
                    .help("Drag the divider to compare the original and edited photo. The same frame is shown on both sides to keep the photograph aligned.")
                Menu {
                    Toggle("Highlight & Shadow Clipping", isOn: $model.showClipping)
                } label: {
                    Label("Preview Options", systemImage: "ellipsis.circle")
                }
                .labelStyle(.iconOnly)
                .fixedSize()
                .help("Preview Options")
                Picker("Preview Scale",selection:$model.detailPreview) {
                    Text("Fit").tag(false);Text("100%").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:120)
                    .help("100% renders the full-resolution image. Scroll to pan; one image pixel equals one screen pixel.")
            }.foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 8)
            if model.comparison {
                HStack {
                    Text("Before")
                    Slider(value:$model.comparisonPosition,in:0...1).labelsHidden()
                        .accessibilityLabel("Before and after divider")
                        .accessibilityValue("\(Int(model.comparisonPosition*100)) percent before")
                    Text("After")
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,20).padding(.bottom,8)
            }
            if let previewHint {
                Text(previewHint)
                    .font(.caption).foregroundStyle(.secondary).padding(.bottom, 8)
            }
        }.background(Color(nsColor: .underPageBackgroundColor))
    }

    private var previewHint: String? {
        if model.comparison { return "Drag the divider to compare" }
        if model.detailPreview { return model.previewIsDetail ? "100% · Scroll to pan" : "Preparing full-resolution detail…" }
        if model.subjectBrush { return "Paint to refine the subject · Pink marks the selection" }
        if model.pickingLight { return "Click a light source in the photograph" }
        if model.placingFocus { return "Click or drag to position the focus centre" }
        if model.maskOverlayTarget != nil { return "Drag to position the visible mask" }
        if model.section == 2 { return "Drag to position the flare" }
        return nil
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            if model.isFinish {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Finishing Pass", systemImage: "sparkles").font(.headline)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                Divider()
            }
            FXFinishControls()
            Divider()
            Picker("Adjustments", selection: $model.section) {
                Text("Color").tag(0)
                Text("Film").tag(1)
                Text("Light").tag(2)
                Text("Frame").tag(3)
                Text("Lens").tag(4)
                Text("Subject").tag(5)
            }.pickerStyle(.segmented).labelsHidden().padding(12)
                .help("Choose an adjustment group (⌘1–6)")
            Divider()
            Form {
                switch model.section {
                case 0: colorControls
                case 1: filmControls
                case 2: lightControls
                case 3: frameControls
                case 4: FXOpticsControls()
                default: FXSubjectControls()
                }
            }.formStyle(.grouped)
        }.background(Color(nsColor: .windowBackgroundColor)).disabled(model.busy)
    }

    private func hideMask(_ target: Int) {
        if model.maskOverlayTarget == target { model.maskOverlayTarget = nil }
    }

    private var colorDetailsExpanded: Binding<Bool> {
        Binding(get: { model.expandedGroups.contains("More Color Controls") }, set: { expanded in
            if expanded {
                model.expandedGroups.insert("More Color Controls")
            } else {
                model.expandedGroups.remove("More Color Controls")
                hideMask(0)
            }
        })
    }

    private var colorControls: some View {
        Group {
            FXInspectorGroup(effect: .tone, onCollapse: { hideMask(0) }) {
                FXSlider(name: "Exposure", value: $model.settings.exposure, range: -3...3, suffix: " EV", multiplier: 1, decimals: 2)
                FXSlider(name: "Contrast", value: $model.settings.contrast, range: 0.5...1.8)
                FXSlider(name: "Saturation", value: $model.settings.saturation, range: 0...2)
                DisclosureGroup("More Color Controls", isExpanded: colorDetailsExpanded) {
                    FXSlider(name: "Blend", value: $model.settings.filmBlend, range: 0...1)
                    FXSlider(name: "Warmth", value: $model.settings.temperature, range: -1...1)
                    FXSlider(name: "Tint", value: $model.settings.tint, range: -1...1)
                    FXSlider(name: "Black Lift", value: $model.settings.blackLift, range: 0...0.2)
                    FXSlider(name: "Highlight Roll-Off", value: $model.settings.rolloff, range: 0...1)
                    FXSlider(name: "Bleach Bypass", value: $model.settings.bleach, range: 0...1)
                    FXMaskControls(mask:model.featureValue(\.colorMask),target:0,context:"Color")
                }
            }
            FXInspectorGroup(effect: .richness) {
                FXSlider(name: "Color Density (Richness)", value: Binding(get: { model.settings.density }, set: {
                    var s=model.settings; s.version=12; s.densityModel=2; s.density=$0; model.settings=s
                }), range: -1...1)
                if model.settings.densityModel < 2 {
                    Text("This preset retains its earlier density look. Adjust Color Density to use Richness.")
                        .font(.callout).foregroundStyle(.secondary)
                    if model.settings.densityModel == 1 {
                        FXSlider(name: "Highlight Depth", value: $model.settings.densityDepth, range: 0...1)
                    }
                }
                Text("Adds subtractive saturation mainly to already-saturated colours. Positive values make them richer and deeper; negative values soften them. Greys and muted colours are protected. Zero leaves the colour unchanged.").font(.caption).foregroundStyle(.secondary)
            }
            FXInspectorGroup(effect: .skin) {
                FXSlider(name: "Skin Bias", value: Binding(get:{ model.settings.skinBias },set:{
                    var s=model.settings;s.version=12;s.skinBias=$0;model.settings=s
                }), range: -1...1)
                Text("Negative: warmer, deeper and richer. Positive: rosier, lighter and softer. Selects skin-like colours, including similar colours elsewhere; use the Color mask to limit the area.").font(.caption).foregroundStyle(.secondary)
            }
            FXNegativeControls()
            FXInspectorGroup(effect: .splitToning) {
                FXSlider(name: "Shadow Hue", value: $model.settings.shadowHue, range: 0...360, suffix: "°", multiplier: 1)
                FXSlider(name: "Shadow Amount", value: $model.settings.shadowAmount, range: 0...1)
                FXSlider(name: "Highlight Hue", value: $model.settings.highlightHue, range: 0...360, suffix: "°", multiplier: 1)
                FXSlider(name: "Highlight Amount", value: $model.settings.highlightAmount, range: 0...1)
                FXSlider(name: "Balance", value: $model.settings.toneBalance, range: -1...1)
            }
        }
    }
    private var filmControls: some View {
        Group {
            FXInspectorGroup(effect: .bloom, onCollapse: { hideMask(1) }) {
                FXSlider(name: "Amount", value: $model.settings.bloom, range: 0...1, context: "Bloom")
                FXSlider(name: "Radius", value: $model.settings.bloomRadius, range: 0.002...0.1, decimals: 1, context: "Bloom")
                FXSlider(name: "Threshold", value: $model.settings.bloomThreshold, range: 0...1, context: "Bloom")
                FXMaskControls(mask:model.featureValue(\.bloomMask),target:1,context:"Bloom")
            }
            FXInspectorGroup(effect: .halation, onCollapse: { hideMask(2) }) {
                FXSlider(name: "Amount", value: $model.settings.halation, range: 0...1, context: "Halation")
                FXSlider(name: "Radius", value: $model.settings.halationRadius, range: 0.001...0.03, decimals: 2, context: "Halation")
                FXSlider(name: "Threshold", value: $model.settings.halationThreshold, range: 0...1, context: "Halation")
                FXSlider(name: "Hue", value: Binding(get: { model.settings.halationHue < 0 ? 14 : model.settings.halationHue }, set: { model.settings.halationHue=$0 }), range: 0...360, suffix: "°", multiplier: 1, context: "Halation")
                FXSlider(name: "Diffusion", value: $model.settings.halationDiffusion, range: 0...1, context: "Halation")
                FXMaskControls(mask:model.featureValue(\.halationMask),target:2,context:"Halation")
                Text("A coloured glow follows bright edges. Diffusion adds a wider, softer halo. Use a low radius and a red hue for a film-like rim.").font(.caption).foregroundStyle(.secondary)
            }
            FXInspectorGroup(effect: .grain) {
                FXSlider(name: "Amount", value: $model.settings.grain, range: 0...1, context: "Grain")
                DisclosureGroup("Grain Details") {
                    FXSlider(name: "Size", value: $model.settings.grainSize, range: 0.5...4, suffix: "×", multiplier: 1, decimals: 1, context: "Grain")
                    FXSlider(name: "Color", value: $model.settings.grainChroma, range: 0...1, context: "Grain")
                    DisclosureGroup("Tonal Balance") {
                        FXSlider(name:"Shadows",value:model.featureValue(\.grainShadows),range:0...2,context:"Grain")
                        FXSlider(name:"Midtones",value:model.featureValue(\.grainMidtones),range:0...2,context:"Grain")
                        FXSlider(name:"Highlights",value:model.featureValue(\.grainHighlights),range:0...2,context:"Grain")
                        Text("Scales the grain amount in each tonal range. 100% keeps the original balance.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button("New Grain Pattern") {
                        model.settings.grainSeed = Double(Int.random(in: 0...9999))
                        model.undoManager?.setActionName("New Grain Pattern")
                    }
                }
            }
            FXWearControls()
            FXInspectorGroup(effect: .vignette) {
                FXSlider(name: "Amount", value: $model.settings.vignette, range: 0...1, context: "Vignette")
            }
        }
    }
    private var lightControls: some View {
        Group {
            FXInspectorGroup(effect: .flares) {
                FXFlareStylePicker(model: model)
                FXSlider(name: "Intensity", value: model.flareValue(\.intensity), range: 0...2).disabled(model.currentFlare.linkedLight.enabled)
                FXSlider(name: "Size", value: model.flareValue(\.size), range: 0.2...2)
                DisclosureGroup("Flare Details") {
                    FXSlider(name: "Warmth", value: model.flareValue(\.warmth), range: 0...1)
                    FXSlider(name: "Rotation", value: model.flareValue(\.rotation), range: -180...180, suffix: "°", multiplier: 1).disabled(model.currentFlare.linkedLight.enabled)
                    FXSlider(name: "Optical Ghosts", value: model.flareValue(\.ghosts), range: 0...1)
                    if FXFlareCatalog.hasRing(model.currentFlare.style) {
                        FXSlider(name: "Ring Softness", value: model.flareValue(\.ringWidth), range: 0.005...0.12, decimals: 1)
                    }
                    if FXFlareCatalog.hasRays(model.currentFlare.style) {
                        FXSlider(name: "Sun Rays", value: model.flareValue(\.rayAmount), range: 0...1)
                    }
                }
            }
            FXInspectorGroup("Flare Preview") {
                FXFlarePreviewView(model: model)
            }
            FXFlareLayersView()
            FXInspectorGroup("Layer Mask", onCollapse: { hideMask(3) }) {
                FXMaskControls(mask:model.flareValue(\.flareMask),target:3,context:"Flare")
            }
            FXLinkedLightControls()
            FXInspectorGroup("Position") {
                FXSlider(name: "Horizontal", value: model.flareValue(\.x), range: 0...1).disabled(model.currentFlare.linkedLight.enabled)
                FXSlider(name: "Vertical", value: model.flareValue(\.y), range: 0...1).disabled(model.currentFlare.linkedLight.enabled)
                Toggle("Show Position Marker", isOn: $model.showGuide)
                Text(model.currentFlare.linkedLight.enabled ? "Linked placement is active. Use Light Source for brightness and position trims. Dragging here switches back to manual placement." : "Drag on the image or enter coordinates to place the light. Increase Intensity to make the flare visible.").font(.caption).foregroundStyle(.secondary)
            }
            FXInspectorGroup(effect: .leak) {
                FXSlider(name: "Amount", value: $model.settings.leakAmount, range: 0...2, context: "Light Leak")
                FXSlider(name: "Position", value: $model.settings.leakPosition, range: 0...1, context: "Light Leak")
                FXSlider(name: "Width", value: $model.settings.leakWidth, range: 0.02...0.7, context: "Light Leak")
                FXSlider(name: "Rotation", value: $model.settings.leakRotation, range: -90...90, suffix: "°", multiplier: 1, context: "Light Leak")
                FXSlider(name: "Warmth", value: $model.settings.leakWarmth, range: 0...1, context: "Light Leak")
                Text("A soft exposure streak with a warm core and coloured edges. Combines independently with any lens flare.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var frameControls: some View {
        Group {
            Section("Border") {
                Picker("Style", selection: Binding(get: { model.settings.frameStyle }, set: { style in
                    if style == 11 && model.settings.borderScan == nil { model.importBorder(); return }
                    var s=model.settings; s.frameStyle=style; s.frameAspectFill=true; s.version=12
                    if style == 2 { s.frameColor=2; s.frameWidth=0.065 }
                    if style == 3 || style == 4 { s.frameColor=0; s.frameWidth=style == 4 ? 0.08 : 0.035; s.frameCorner=0.008 }
                    if style == 5 { s.frameColor=3; s.frameWidth=0.18; s.frameCorner=0 }
                    if (7...10).contains(style) {
                        s.frameAspect=style == 10 ? 1 : 0
                        s.frameColor=style == 10 ? 2 : 0; s.frameCorner=style == 10 ? 0.007 : 0.002
                        s.frameWidth=style == 7 ? 0.23 : style == 8 ? 0.055 : style == 9 ? 0.07 : 0.29
                        s.frameTexture=0.45; s.frameWear=0.1; s.filmEdgeRoughness=0.35; s.filmFog=0.25
                    }
                    if style == 6 { s.frameColor=5; s.frameWidth=0.22; s.frameCorner=0 }
                    model.settings=s
                })) {
                    Text("None").tag(0)
                    Text("Even Border").tag(1)
                    Text("Instant Print").tag(2)
                    Text("Film Edge").tag(3)
                    Text("35mm Sprockets").tag(4)
                    Text("Gallery Mat").tag(5)
                    Text("Taped Print").tag(6)
                    Text("35mm Full Gate").tag(7)
                    Text("120 Negative").tag(8)
                    Text("Sheet Film").tag(9)
                    Text("Slide Mount").tag(10)
                    Text("Scanned Border").tag(11)
                }
                if model.settings.frameStyle != 0 {
                    Picker("Color", selection: Binding(get: { model.settings.frameColor }, set: {
                        var s=model.settings; s.version=12; s.frameColor=$0; model.settings=s
                    })) {
                        Text("Black").tag(0)
                        Text("White").tag(1)
                        Text("Warm Paper").tag(2)
                        Text("Oxblood").tag(3)
                        Text("Sage").tag(4)
                        Text("Blue Grey").tag(5)
                        Text("Custom").tag(6)
                    }
                    if model.settings.frameColor == 6 {
                        ColorPicker("Custom Color", selection: Binding(get: {
                            Color(red:model.settings.frameRed,green:model.settings.frameGreen,blue:model.settings.frameBlue)
                        }, set: { color in
                            guard let c=NSColor(color).usingColorSpace(.sRGB) else { return }
                            var s=model.settings; s.version=12; s.frameRed=c.redComponent; s.frameGreen=c.greenComponent; s.frameBlue=c.blueComponent
                            model.settings=s
                        }), supportsOpacity: false)
                    }
                    if model.settings.frameStyle != 11 {
                        FXSlider(name: "Width", value: $model.settings.frameWidth, range: 0...0.35, decimals: 1)
                    }
                }
            }
            if model.settings.frameStyle == 0 || model.settings.frameStyle == 11 {
                FXScanControls()
            }
            if model.settings.frameStyle != 0 && model.settings.frameStyle != 11 {
                Section {
                    Picker("Aspect Ratio", selection: Binding(get:{model.settings.frameAspect},set:{value in
                        var s=model.settings;s.frameAspect=value;s.frameAspectFill=true;model.settings=s
                    })) {
                        Text("Match Image").tag(0)
                        Text("Square (1:1)").tag(1)
                        Text("Portrait (4:5)").tag(2)
                        Text("Landscape (3:2)").tag(3)
                        Text("Widescreen (16:9)").tag(4)
                        Text("Cinema (2.39:1)").tag(5)
                    }
                    if !model.settings.frameAspectFill && model.settings.frameAspect > 0 && model.settings.frameStyle != 0 {
                        Button("Apply Canvas Crop") {model.settings.frameAspectFill=true}
                            .help("Fill this canvas with a centred photo crop. Your original file stays unchanged.")
                    }
                } header: { Text("Canvas") } footer: {
                    Text("Aspect Ratio crops the photo centrally to fill the canvas without stretching. Match Image keeps the complete photo. Instant Print adds a deeper lower margin. Film borders keep enough space for their markings. Rounded corners, wear and irregular gates overlap the image’s edge. The new film borders are generated effects, not scanned film.")
                }
                FXInspectorGroup("Surface & Edges") {
                    FXSlider(name: "Corner Radius", value: $model.settings.frameCorner, range: 0...0.05, decimals: 1)
                    FXSlider(name: model.settings.frameStyle >= 7 ? "Surface Texture" : "Paper Texture", value: $model.settings.frameTexture, range: 0...1)
                    FXSlider(name: "Edge Wear", value: $model.settings.frameWear, range: 0...1)
                }
            }
            if (7...9).contains(model.settings.frameStyle) {
                FXInspectorGroup("Film Rebate") {
                    FXSlider(name: "Gate Irregularity", value: $model.settings.filmEdgeRoughness, range: 0...1)
                    FXSlider(name: "Rebate Fog", value: $model.settings.filmFog, range: 0...1)
                    Text("Uneven aperture edges and warm fogging on the film outside the photograph.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if model.settings.frameStyle == 3 || model.settings.frameStyle == 4 || (7...10).contains(model.settings.frameStyle) {
                FXInspectorGroup("Film Markings") {
                    Picker("Edge Direction", selection: $model.settings.frameOrientation) {
                        Text("Automatic").tag(0)
                        Text("Top & Bottom").tag(1)
                        Text("Left & Right").tag(2)
                    }
                    Toggle("Show Markings", isOn: $model.settings.frameMarks)
                    TextField("Edge Text", text: Binding(get: { model.settings.frameCaption }, set: { model.settings.frameCaption=String($0.prefix(48)) }))
                        .disabled(!model.settings.frameMarks)
                    Stepper("Frame Number: \(model.settings.frameNumber)", value: $model.settings.frameNumber, in: 1...99)
                        .disabled(!model.settings.frameMarks)
                }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if model.detailPreview && model.previewIsDetail, let img=(model.showOriginal ? model.before : model.preview) {
            FXDetailPreview(image:img,before:model.comparison ? model.alignedBefore:nil,position:$model.comparisonPosition,displayScale:model.displayScale)
        } else { fitPreview }
    }

    private var fitPreview: some View {
        GeometryReader { geo in
            let img = (model.showOriginal ? model.before : model.preview) ?? model.before
            let ratio = (img?.size.width ?? 1) / max(1, img?.size.height ?? 1)
            let width = min(geo.size.width, geo.size.height * ratio)
            let height = width / ratio
            let rect = model.placementRect
            ZStack {
                if let img {
                    ZStack(alignment: .topLeading) {
                        if model.comparison, let before=model.alignedBefore {
                            FXComparisonPreview(image:img,before:before,position:$model.comparisonPosition)
                                .frame(width:width,height:height).clipped()
                        } else {
                            Image(nsImage: img).resizable().interpolation(.high).frame(width: width, height: height)
                        }
                        if model.subjectBrush && !model.subjectStroke.isEmpty {
                            Path {path in
                                let points=model.subjectStroke.map {CGPoint(x:width*(rect.minX+$0.x*rect.width),y:height*(rect.minY+$0.y*rect.height))}
                                if let first=points.first {path.move(to:first);for point in points.dropFirst(){path.addLine(to:point)}}
                            }.stroke(model.subjectErase ? Color.white.opacity(0.6):Color.pink.opacity(0.6),style:StrokeStyle(lineWidth:2*model.subjectBrushRadius*min(width*rect.width,height*rect.height),lineCap:.round,lineJoin:.round))
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        if model.placingFocus && !model.showOriginal && !model.comparison {
                            Ellipse().stroke(.white.opacity(0.8),style:StrokeStyle(lineWidth:1,dash:[4,4]))
                                .frame(width:2*min(width*rect.width,height*rect.height)*model.settings.optics.focus/sqrt(model.settings.lensCharacter.focusAspect),
                                       height:2*min(width*rect.width,height*rect.height)*model.settings.optics.focus*sqrt(model.settings.lensCharacter.focusAspect))
                                .position(x:width*(rect.minX+rect.width*model.settings.optics.x),y:height*(rect.minY+rect.height*model.settings.optics.y))
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        if model.section == 2 && model.showGuide && !model.showOriginal && !model.comparison && model.maskOverlayTarget == nil {
                            Circle().stroke(.white, lineWidth: 1).frame(width: 18, height: 18)
                                .overlay(Circle().fill(.white).frame(width: 4, height: 4))
                                .shadow(color: .black, radius: 2)
                                .position(x: width * (rect.minX + rect.width * (model.currentFlare.linkedLight.enabled ? model.resolvedFlare.x : model.currentFlare.x)),
                                          y: height * (rect.minY + rect.height * (model.currentFlare.linkedLight.enabled ? model.resolvedFlare.y : model.currentFlare.y)))
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .frame(width: width, height: height).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        if model.subjectBrush {
                            guard !model.busy,!model.previewBusy,!model.showOriginal,!model.comparison,!model.detailPreview,
                                  width>0,height>0,model.settings.subject.bitmap != nil else {return}
                            let box=CGRect(x:rect.minX*width,y:rect.minY*height,width:rect.width*width,height:rect.height*height)
                            guard box.contains(v.location) else {return}
                            let point=FXPathPoint(x:(v.location.x-box.minX)/box.width,y:(v.location.y-box.minY)/box.height)
                            if model.subjectStroke.count<512 {model.subjectStroke.append(point)}
                            return
                        }
                        guard model.section == 2 || model.maskOverlayTarget != nil || model.placingFocus, !model.busy, !model.showOriginal,
                              !model.detailPreview, !model.comparison, width > 0, height > 0 else { return }
                        if model.pickingLight && !CGRect(x:rect.minX*width,y:rect.minY*height,width:rect.width*width,height:rect.height*height).contains(v.location) { return }
                        if !model.adjusting { model.window?.makeFirstResponder(nil) }
                        model.beginAdjustment()
                        var s = model.settings
                        let x = min(1, max(0, (v.location.x / width - rect.minX) / rect.width))
                        let y = min(1, max(0, (v.location.y / height - rect.minY) / rect.height))
                        if let target=model.maskOverlayTarget {
                            if target==0 { s.colorMask.x=x;s.colorMask.y=y }
                            if target==1 { s.bloomMask.x=x;s.bloomMask.y=y }
                            if target==2 { s.halationMask.x=x;s.halationMask.y=y }
                            if target==3 {var light=model.currentFlare;light.flareMask.x=x;light.flareMask.y=y;model.updateFlare(light);return}
                        } else if model.pickingLight {
                            var light=model.currentFlare;light.linkedLight.x=x;light.linkedLight.y=y;model.updateFlare(light);return
                        } else if model.placingFocus {
                            s.optics.x=x; s.optics.y=y
                        } else {var light=model.currentFlare;light.x=x;light.y=y;light.linkedLight.enabled=false;model.updateFlare(light);return}
                        model.settings = s
                    }.onEnded { _ in
                        if model.subjectBrush {
                            model.addSubjectStroke(model.subjectStroke);model.subjectStroke=[];return
                        }
                        if model.pickingLight && model.adjusting {
                            var settings=model.currentFlare;settings.linkedLight.enabled=true;settings.version=12
                            model.updateFlare(settings);model.pickingLight=false
                        }
                        model.endAdjustment()
                    }, including:model.comparison ? .subviews:.all)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(model.showOriginal ? (model.isFinish ? "Before Finish" : "Original") : "Edited") preview of \(model.title)")
                    .accessibilityHint("Use the Light or Lens inspector’s position controls for keyboard placement.")
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

private extension NSToolbarItem.Identifier {
    static let openPhoto = Self("PrismFX.Open")
    static let snapshots = Self("Dunkelkammer.Snapshots")
    static let presets = Self("PrismFX.Presets")
    static let compare = Self("PrismFX.Compare")
    static let inspector = Self("PrismFX.Inspector")
}

final class FXAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let job: FXJob?
    let initialInput: URL?
    var model: EditorModel?
    var window: NSWindow?
    private let history = UndoManager()
    private var observation: AnyCancellable?
    private var flarePanelController: FXFlarePreviewPanelController?
    init(job: FXJob?, initialInput: URL? = nil) { self.job = job; self.initialInput = initialInput }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            if let iconURL=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),
               let icon=NSImage(contentsOf:iconURL) { NSApp.applicationIconImage=icon }
            let model = try EditorModel(job: job, initialInput: initialInput)
            self.model = model
            model.undoManager = history
            history.levelsOfUndo = 100
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            self.window = window
            model.window = window
            model.presentFlarePanel = { [weak self] in self?.showFlarePreview() }
            model.displayScale = window.backingScaleFactor
            window.contentView = NSHostingView(rootView: EditorView(model: model))
            window.minSize = NSSize(width: 800, height: 570)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.toolbarStyle = .unified
            let toolbar = NSToolbar(identifier: "PrismFX.EditorToolbar")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            toolbar.allowsUserCustomization = true
            toolbar.autosavesConfiguration = true
            window.toolbar = toolbar
            makeMenus()
            refreshWindow()
            observation = model.objectWillChange.sink { [weak self] in
                DispatchQueue.main.async { self?.refreshWindow() }
            }
            window.center()
            window.setFrameAutosaveName("PrismFX.EditorWindow")
            #if DEBUG
            if let name = ProcessInfo.processInfo.environment["PRISMFX_UI_TEST_APPEARANCE"] {
                window.appearance = NSAppearance(named: name == "dark" ? .darkAqua : .aqua)
            }
            if ProcessInfo.processInfo.environment["PRISMFX_UI_TEST_COMPACT"] == "1" {
                window.setContentSize(NSSize(width: 800, height: 530))
            }
            #endif
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if model.welcomeEveryLaunch {model.welcomePresented=true} else {model.offerRecovery()}
        } catch {
            if let job { try? ("error\n" + error.localizedDescription).write(toFile: job.response, atomically: true, encoding: .utf8) }
            let alert = NSAlert(); alert.messageText = "Analogue Atelier Couldn’t Open"; alert.informativeText = error.localizedDescription
            alert.runModal(); NSApp.terminate(nil)
        }
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        if let window { model?.displayScale=window.backingScaleFactor }
    }

    private func refreshWindow() {
        guard let model, let window else { return }
        window.title = model.title
        window.subtitle = model.isDemo ? "Demo 0.17 · Sample Image" : "Demo 0.17 · \(model.dimensions)"
        for item in window.toolbar?.items ?? [] {
            item.isEnabled = !model.busy
            if let group = item as? NSToolbarItemGroup { group.selectedIndex = model.showOriginal ? 0 : 1 }
            if item.itemIdentifier == .inspector { item.toolTip = model.inspectorVisible ? "Hide Inspector (⌥⌘I)" : "Show Inspector (⌥⌘I)" }
        }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        (job == nil ? [.openPhoto] : []) + [.presets, .snapshots, .flexibleSpace, .compare, .inspector]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        (job == nil ? [.openPhoto] : []) + [.presets, .flexibleSpace, .compare, .inspector]
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if id == .compare {
            let group = NSToolbarItemGroup(itemIdentifier: id, titles: ["Original", "Edited"], selectionMode: .selectOne,
                                          labels: ["Original", "Edited"], target: self, action: #selector(compare(_:)))
            group.label = "Compare"
            group.paletteLabel = "Compare Original and Edited"
            group.selectedIndex = model?.showOriginal == true ? 0 : 1
            group.toolTip = "Compare with the original (⌘\\)"
            return group
        }
        if id == .presets {
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = "Presets"; item.paletteLabel = "Presets"
            item.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Presets")
            item.menu = presetMenu()
            item.toolTip = "Apply, load, or save a preset"
            return item
        }
        let item = NSToolbarItem(itemIdentifier: id)
        item.target = self
        if id == .openPhoto {
            item.label = "Open"; item.paletteLabel = "Open Image"
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Open Image")
            item.action = #selector(openPhoto)
            item.toolTip = "Open Image (⌘O)"
        } else if id == .snapshots {
            item.label="Snapshots";item.paletteLabel="Look Snapshots"
            item.image=NSImage(systemSymbolName:"square.stack.3d.up",accessibilityDescription:"Look Snapshots")
            item.action=#selector(showSnapshots);item.toolTip="Save and compare look snapshots (⌥⌘L)"
        } else if id == .inspector {
            item.label = "Inspector"; item.paletteLabel = "Show or Hide Inspector"
            item.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "Inspector")
            item.action = #selector(toggleInspector)
        } else { return nil }
        return item
    }

    @discardableResult private func item(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "", modifiers: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target ?? self
        menu.addItem(item)
        return item
    }
    private func submenu(_ bar: NSMenu, _ title: String) -> NSMenu {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title); parent.submenu = menu; bar.addItem(parent)
        return menu
    }
    private func presetMenu() -> NSMenu {
        let menu = NSMenu(title: "Presets")
        for (tag, title) in ["Neutral", "Warm Print", "Cool Cinema", "Faded Monochrome", "Sunwashed Instant", "Burnt 35mm", "Oxblood Gallery", "Prism Memory", "Archive Print"].enumerated() {
            item(menu, title, #selector(chooseLook(_:))).tag = tag
        }
        menu.addItem(.separator())
        item(menu, "Load Preset…", #selector(loadPreset))
        item(menu, "Save Preset…", #selector(savePreset))
        return menu
    }
    private func makeMenus() {
        let bar = NSMenu()
        let app = submenu(bar, "Analogue Atelier")
        item(app, "About Analogue Atelier", #selector(about))
        app.addItem(.separator())
        let services = submenu(app, "Services"); NSApp.servicesMenu = services
        app.addItem(.separator())
        item(app, "Hide Analogue Atelier", #selector(NSApplication.hide(_:)), "h", target: NSApp)
        item(app, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", modifiers: [.command, .option], target: NSApp)
        item(app, "Show All", #selector(NSApplication.unhideAllApplications(_:)), target: NSApp)
        app.addItem(.separator())
        item(app, "Quit Analogue Atelier", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let file = submenu(bar, "File")
        if job == nil { item(file, "Open Image…", #selector(openPhoto), "o") }
        item(file, model?.applyTitle ?? "Apply", #selector(apply), "s")
        file.addItem(.separator())
        item(file, "Load Preset…", #selector(loadPreset), "o", modifiers: [.command, .option])
        item(file, "Save Preset…", #selector(savePreset), "s", modifiers: [.command, .shift])
        file.addItem(.separator())
        item(file, "Close", #selector(closeEditor), "w")
        let edit = submenu(bar, "Edit")
        item(edit, "Undo", #selector(undoEdit), "z")
        item(edit, "Redo", #selector(redoEdit), "z", modifiers: [.command, .shift])
        edit.addItem(.separator())
        for (title, action, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            let entry = item(edit, title, action, key); entry.target = nil
        }
        edit.addItem(.separator())
        item(edit, "Reset All Effects", #selector(resetEffects), "r", modifiers: [.command, .option])
        let view = submenu(bar, "View")
        item(view, "Show Original", #selector(toggleOriginal), "\\")
        item(view, "Hide Inspector", #selector(toggleInspector), "i", modifiers: [.command, .option])
        item(view,"Look Snapshots",#selector(showSnapshots),"l",modifiers:[.command,.option])
        item(view, "Flare Preview", #selector(showFlarePreview), "p", modifiers: [.command, .option])
        view.addItem(.separator())
        for (tag, name) in ["Color", "Film", "Light", "Frame", "Lens", "Subject"].enumerated() {
            item(view, name, #selector(selectSection(_:)), String(tag + 1)).tag = tag
        }
        view.addItem(.separator())
        item(view, "Customize Toolbar…", #selector(customizeToolbar))
        item(view, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", modifiers: [.command, .control], target: window)
        let windows = submenu(bar, "Window"); NSApp.windowsMenu = windows
        item(windows, "Minimize", #selector(NSWindow.miniaturize(_:)), "m", target: window)
        item(windows, "Zoom", #selector(NSWindow.performZoom(_:)), target: window)
        let help = submenu(bar, "Help"); NSApp.helpMenu = help
        item(help, "Welcome & Quick Tour", #selector(showWelcome))
        item(help, "Analogue Atelier Help", #selector(showHelp), "?", modifiers: [.command])
        NSApp.mainMenu = bar
    }

    @objc private func showWelcome() {
        guard model?.busy == false,window?.attachedSheet == nil else {return}
        model?.welcomePage=0;model?.welcomePresented=true
    }
    @objc private func openPhoto() { guard model?.busy == false, job == nil else { return }; model?.openImage() }
    @objc private func apply() { guard model?.preview != nil else { return }; model?.apply() }
    @objc private func loadPreset() { guard model?.busy == false else { return }; model?.loadSettings() }
    @objc private func savePreset() { guard model?.busy == false else { return }; model?.saveSettings() }
    @objc private func closeEditor() {
        if flarePanelController?.window?.isKeyWindow == true { flarePanelController?.close() }
        else { window?.performClose(nil) }
    }
    @objc private func showSnapshots() {
        guard model?.busy==false else {return}
        window?.makeFirstResponder(nil);model?.snapshotsPresented=true
    }
    @objc private func showFlarePreview() {
        guard let model else { return }
        window?.makeFirstResponder(nil)
        if flarePanelController == nil { flarePanelController=FXFlarePreviewPanelController(model:model) }
        flarePanelController?.showWindow(nil)
        flarePanelController?.window?.makeKeyAndOrderFront(nil)
    }
    @objc private func chooseLook(_ sender: NSMenuItem) {
        guard model?.busy == false else { return }
        window?.makeFirstResponder(nil)
        if let model {model.settings=model.settings.replacingEffects(with:.look(sender.tag))}
        history.setActionName("Apply Preset")
    }
    @objc private func compare(_ sender: NSToolbarItemGroup) { model?.showOriginal = sender.selectedIndex == 0 }
    @objc private func toggleOriginal() { model?.showOriginal.toggle() }
    @objc private func toggleInspector() { window?.makeFirstResponder(nil); model?.inspectorVisible.toggle() }
    @objc private func selectSection(_ sender: NSMenuItem) {
        window?.makeFirstResponder(nil)
        model?.section = sender.tag; model?.inspectorVisible = true
    }
    @objc private func resetEffects() { window?.makeFirstResponder(nil); if let model {model.settings=model.settings.replacingEffects(with:FXSettings())}; history.setActionName("Reset All Effects") }
    @objc private func undoEdit() {
        if let text = (window?.attachedSheet ?? window)?.firstResponder as? NSTextView, text.undoManager?.canUndo == true { text.undoManager?.undo() }
        else { window?.makeFirstResponder(nil); history.undo() }
    }
    @objc private func redoEdit() {
        if let text = (window?.attachedSheet ?? window)?.firstResponder as? NSTextView, text.undoManager?.canRedo == true { text.undoManager?.redo() }
        else { window?.makeFirstResponder(nil); history.redo() }
    }
    @objc private func customizeToolbar() { window?.toolbar?.runCustomizationPalette(nil) }
    @objc private func about() {
        var options: [NSApplication.AboutPanelOptionKey:Any] = [:]
        if let url=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),let icon=NSImage(contentsOf:url) {
            options[.applicationIcon]=icon
        }
        NSApp.orderFrontStandardAboutPanel(options:options)
    }
    @objc private func showHelp() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Editing with Analogue Atelier"
        alert.informativeText = "Choose Color, Film, Light, Frame, Lens or Subject in the inspector. Finish Amount blends the complete look while keeping the frame unchanged. Open an effect to change its settings or switch it off while you compare. Drag a slider or enter an exact value. Use Original and Edited in the toolbar to compare.\n\nSubject > Detect Subject selects foreground objects. Show Subject Mask reveals the selection; Paint Corrections adds or subtracts areas in Fit view. Choose Background for Lens or Slow Shutter to protect your subject. Enable the effect in its own tab.\n\nTo place a flare, open Light and drag in Fit view. Add independent flares under Flare Layers. Local masks intersect your subject selection.\n\nUse 100% to inspect detail. Choose View > Look Snapshots to save alternative looks. Undo (⌘Z) reverses an adjustment. Apply (⌘S) saves a full-resolution 16-bit TIFF and returns it to Lightroom. Export that selected TIFF in your chosen format from Lightroom.\n\nThis is Demo 0.17, with no watermark or expiry. Reopen Help > Welcome & Quick Tour for the introduction."
        alert.beginSheetModal(for: window)
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let model else { return false }
        if item.action == #selector(undoEdit) {
            let manager = ((window?.attachedSheet ?? window)?.firstResponder as? NSTextView)?.undoManager ?? history
            item.title = manager.undoMenuItemTitle
            return !model.busy && manager.canUndo
        }
        if item.action == #selector(redoEdit) {
            let manager = ((window?.attachedSheet ?? window)?.firstResponder as? NSTextView)?.undoManager ?? history
            item.title = manager.redoMenuItemTitle
            return !model.busy && manager.canRedo
        }
        if item.action == #selector(toggleOriginal) { item.state = model.showOriginal ? .on : .off }
        if item.action == #selector(toggleInspector) { item.title = model.inspectorVisible ? "Hide Inspector" : "Show Inspector" }
        if item.action == #selector(selectSection(_:)) { item.state = model.inspectorVisible && model.section == item.tag ? .on : .off }
        if item.action == #selector(apply) { return !model.busy && !model.batchLoading && !model.previewBusy && model.subjectProblem == nil && model.preview != nil }
        if item.action == #selector(resetEffects) { return !model.busy && model.settings != FXSettings() }
        return !model.busy
    }
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { history }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model?.busy != true else { NSSound.beep(); return false }
        NSApp.terminate(nil); return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.prepareToClose() == false ? .terminateCancel : .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let job, model?.finished != true, !FileManager.default.fileExists(atPath: job.response) {
            try? "cancel".write(toFile: job.response, atomically: true, encoding: .utf8)
        }
    }
}
