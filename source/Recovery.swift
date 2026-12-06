import AppKit
import CryptoKit
import Darwin

/// A process-scoped lease survives a Lightroom restart while an orphan renderer
/// finishes. The OS releases it on a crash; never unlink an active lock inode.
final class FXOutputLease {
    private let descriptor: Int32
    init(output:URL) throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("Dunkelkammer-Locks",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let name=SHA256.hash(data:Data(output.standardizedFileURL.path.utf8)).map { String(format:"%02x",$0) }.joined()
        let file=folder.appendingPathComponent(name+".lock")
        descriptor=Darwin.open(file.path,O_CREAT|O_RDWR,0o600)
        guard descriptor >= 0 else { throw FXError.message("Could not protect this output while saving. Check free disk space.") }
        guard flock(descriptor,LOCK_EX|LOCK_NB)==0 else {
            Darwin.close(descriptor)
            throw FXError.message("This photograph is still being processed by another Analogue Atelier session. Resume again after that render finishes.")
        }
    }
    deinit { flock(descriptor,LOCK_UN);Darwin.close(descriptor) }
    static func temporary(output:URL,artifactID:String?) -> URL {
        let name=artifactID.map { SHA256.hash(data:Data($0.utf8)).map { String(format:"%02x",$0) }.joined() } ?? UUID().uuidString
        return output.deletingLastPathComponent().appendingPathComponent(".dunkelkammer-\(name).tif")
    }
    static func clearTemporary(output:URL,artifactID:String?) throws {
        guard let artifactID else { return }
        let temp=temporary(output:output,artifactID:artifactID)
        for url in [temp,temp.appendingPathExtension("json")] where FileManager.default.fileExists(atPath:url.path) {
            try FileManager.default.removeItem(at:url)
        }
    }
}

struct FXWorkflowState: Codable {
    struct Item: Codable {
        var source: String
        var uuid: String?
        var output: String
        var status: String
        var message: String?
        var sourceMode: FXSourceMode? = nil
    }
    var version: Int
    var id: String
    var kind: String
    var catalog: String
    var created: String
    var phase: String
    var items: [Item]

    func validate() throws {
        guard version == 1, UUID(uuidString:id) != nil, ["edit","batch","finish"].contains(kind),
              catalog.hasPrefix("/"), ["editing","ready","paused","complete"].contains(phase),
              !items.isEmpty, items.count <= 100000,
              kind != "finish" || items.allSatisfy({ $0.sourceMode == .finish }),
              Set(items.map(\.output)).count == items.count,
              items.allSatisfy({ $0.source.hasPrefix("/") && $0.output.hasPrefix("/") && $0.source != $0.output && ["pending","failed","complete"].contains($0.status) }) else {
            throw FXError.message("The saved workflow is invalid or from an unsupported version. Its files have been kept.")
        }
    }
}

struct FXDraft: Codable {
    var version = 1
    var original: String
    var originalUUID: String?
    var settings: FXSettings
    var updated = Date()
}

/// Serial atomic snapshots are independent of the rendering queue, so a slow
/// preview cannot delay recovery. Closing flushes the latest committed controls.
final class FXDraftStore {
    let url: URL
    private let queue = DispatchQueue(label:"PrismFX.recovery",qos:.utility)
    private var pending: DispatchWorkItem?
    init(url:URL) { self.url=url }

    static func support() throws -> URL {
        let base=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        let root=base.appendingPathComponent("Dunkelkammer",isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        return root
    }
    static func standalone(_ source:String) throws -> URL {
        let name=SHA256.hash(data:Data(source.utf8)).map { String(format:"%02x",$0) }.joined()
        return try support().appendingPathComponent("Sessions",isDirectory:true).appendingPathComponent(name+".json")
    }
    func read(original:String,uuid:String?) throws -> FXDraft? {
        guard FileManager.default.fileExists(atPath:url.path) else { return nil }
        let draft=try JSONDecoder().decode(FXDraft.self,from:Data(contentsOf:url))
        guard draft.version == 1, draft.originalUUID == uuid,
              uuid != nil || draft.original == original else { throw FXError.message("The recovery settings belong to a different photograph.") }
        _=try draft.settings.validated()
        return draft
    }
    private func write(_ draft:FXDraft) throws {
        _=try draft.settings.validated()
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(draft).write(to:url,options:.atomic)
    }
    func schedule(_ draft:FXDraft, failure:@escaping (Error)->Void) {
        pending?.cancel()
        let work=DispatchWorkItem { [self] in
            do { try write(draft) } catch { DispatchQueue.main.async { failure(error) } }
        }
        pending=work;queue.asyncAfter(deadline:.now()+0.35,execute:work)
    }
    func flush(_ draft:FXDraft) throws {
        pending?.cancel();pending=nil
        try queue.sync { try write(draft) }
    }
    func clear() throws {
        pending?.cancel();pending=nil
        try queue.sync {
            if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
        }
    }
}

extension FXWorkflow {
    static func commit(_ job:FXJob) throws {
        let data=try Data(contentsOf:URL(fileURLWithPath:job.input))
        guard data.count <= 16*1024*1024 else { throw FXError.message("The workflow record is too large.") }
        let state=try JSONDecoder().decode(FXWorkflowState.self,from:data)
        try state.validate()
        // Re-encode validated data; an interrupted write leaves the previous
        // complete manifest intact. The caller must stop if this fails.
        try JSONEncoder().encode(state).write(to:URL(fileURLWithPath:job.output),options:.atomic)
    }

    static func checkOutput(_ job:FXJob) throws -> String {
        let fm=FileManager.default, output=URL(fileURLWithPath:job.output)
        let lease=try FXOutputLease(output:output);defer { withExtendedLifetime(lease) {} }
        let sidecar=URL(fileURLWithPath:job.output+".dunkelkammer.json")
        let hasImage=fm.fileExists(atPath:output.path), hasRecipe=fm.fileExists(atPath:sidecar.path)
        guard !fm.fileExists(atPath:job.output+".prismfx.json") else { throw FXError.message("A different result uses this filename. Nothing was replaced: \(job.output)") }
        if !hasImage && !hasRecipe { try FXOutputLease.clearTemporary(output:output,artifactID:job.artifactID);return "missing" }
        guard hasRecipe, let id=job.artifactID, let settingsPath=job.settingsPath else {
            throw FXError.message("An unverified file uses this output name. Nothing was replaced: \(job.output)")
        }
        let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:sidecar))
        guard recipe.application == "Dunkelkammer", recipe.artifactID == id,
              recipe.originalUUID == job.originalUUID,
              (recipe.sourceMode ?? .original) == (job.sourceMode ?? .original),
              job.originalUUID != nil || recipe.original == job.original,
              try recipe.settings.validated() == settings(at:settingsPath) else {
            throw FXError.message("The existing TIFF or settings belong to a different edit. Nothing was replaced: \(job.output)")
        }
        if !hasImage {
            // Only our own verified sidecar, committed immediately before a
            // crashed TIFF rename, may be rolled back for an automatic retry.
            try fm.removeItem(at:sidecar)
            try FXOutputLease.clearTemporary(output:output,artifactID:job.artifactID)
            return "missing"
        }
        _=try FXSourceQuality.inspect(output,requireLightroomTIFF:true)
        try FXOutputLease.clearTemporary(output:output,artifactID:job.artifactID)
        return "ready"
    }
}
