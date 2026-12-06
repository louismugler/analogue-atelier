import AppKit
import CoreImage

enum FXWorkflow {
    static func settings(at path: String) throws -> FXSettings {
        let data=try Data(contentsOf:URL(fileURLWithPath:path)), decoder=JSONDecoder()
        if let recipe=try? decoder.decode(FXRecipe.self,from:data) { return try recipe.settings.validated() }
        if let draft=try? decoder.decode(FXDraft.self,from:data), draft.version == 1 { return try draft.settings.validated() }
        return try decoder.decode(FXSettings.self,from:data).validated()
    }

    static func writeSettings(_ settings:FXSettings, to path:String) throws {
        let encoder=JSONEncoder(); encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        try encoder.encode(settings.validated()).write(to:URL(fileURLWithPath:path),options:.atomic)
    }

    // A file protocol avoids shell interpolation and a second JSON implementation
    // in Lua. Every variable path is a JSON string or a single-quoted argument.
    static func inspect(_ job:FXJob) throws {
        let recipe=try JSONDecoder().decode(FXRecipe.self,from:Data(contentsOf:URL(fileURLWithPath:job.input)))
        guard ["Dunkelkammer","PrismFX"].contains(recipe.application), recipe.original.hasPrefix("/") else {
            throw FXError.message("This settings file does not identify an original Lightroom photo.")
        }
        try (recipe.sourceMode ?? .original).rawValue.write(toFile:job.response+".source-mode",atomically:true,encoding:.utf8)
        try writeSettings(recipe.settings,to:job.output)
        try recipe.original.write(toFile:job.response+".original",atomically:true,encoding:.utf8)
        try (recipe.originalUUID ?? "").write(toFile:job.response+".uuid",atomically:true,encoding:.utf8)
    }

    static func render(_ job:FXJob) throws {
        guard let path=job.settingsPath else { throw FXError.message("The batch settings are missing.") }
        let input=URL(fileURLWithPath:job.input)
        _=try FXSourceQuality.inspect(input,requireLightroomTIFF:true)
        let params=try settings(at:path), engine=try FXEngine()
        try engine.save(engine.load(input),input:input,output:URL(fileURLWithPath:job.output),
                        settings:params,original:job.original,originalUUID:job.originalUUID,artifactID:job.artifactID,sourceMode:job.sourceMode)
    }

    static func run(_ command:String, path:String) throws {
        let job=try JSONDecoder().decode(FXJob.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
        do {
            switch command {
            case "--inspect-recipe": try inspect(job)
            case "--workflow-home":
                let root=try FXDraftStore.support().appendingPathComponent("Workflows",isDirectory:true)
                try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
                try root.path.write(toFile:job.output,atomically:true,encoding:.utf8)
            case "--commit-state": try commit(job)
            case "--copy-settings": try writeSettings(settings(at:job.input),to:job.output)
            case "--check-output": try checkOutput(job).write(toFile:job.response+".state",atomically:true,encoding:.utf8)
            default: try render(job)
            }
            try "ok".write(toFile:job.response,atomically:true,encoding:.utf8)
        } catch {
            try? ("error\n"+error.localizedDescription).write(toFile:job.response,atomically:true,encoding:.utf8)
            throw error
        }
    }
}

/// Shared by Fit and 100% previews. Dragging changes only the display split.
/// In a scroll view the divider remains inside the visible image area while panning.
final class FXComparisonImageView:NSImageView {
    override var intrinsicContentSize:NSSize { NSSize(width:NSView.noIntrinsicMetric,height:NSView.noIntrinsicMetric) }
    var beforeImage:NSImage? { didSet { needsDisplay=true } }
    var fraction:CGFloat=0.5 { didSet { needsDisplay=true } }
    var onChange:((Double)->Void)?
    private var comparisonBounds:NSRect { bounds.intersection(visibleRect) }
    override var acceptsFirstResponder:Bool { beforeImage != nil }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        guard let beforeImage else { return }
        let visible=comparisonBounds, x=visible.minX+visible.width*fraction
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:NSRect(x:bounds.minX,y:bounds.minY,width:max(0,x-bounds.minX),height:bounds.height)).addClip()
        beforeImage.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        NSGraphicsContext.restoreGraphicsState()
        let line=NSBezierPath();line.move(to:NSPoint(x:x,y:visible.minY));line.line(to:NSPoint(x:x,y:visible.maxY))
        NSColor.black.withAlphaComponent(0.65).setStroke();line.lineWidth=3;line.stroke()
        NSColor.white.setStroke();line.lineWidth=1;line.stroke()
        let knob=NSRect(x:x-12,y:visible.midY-12,width:24,height:24)
        NSColor.controlBackgroundColor.setFill();NSBezierPath(ovalIn:knob).fill()
        NSColor.labelColor.setStroke()
        let arrows=NSBezierPath()
        for sign:CGFloat in [-1,1] {
            arrows.move(to:NSPoint(x:x+sign*3,y:visible.midY+4))
            arrows.line(to:NSPoint(x:x+sign*7,y:visible.midY))
            arrows.line(to:NSPoint(x:x+sign*3,y:visible.midY-4))
        }
        arrows.lineWidth=1.4;arrows.stroke()
    }
    private func moveDivider(_ event:NSEvent) {
        guard beforeImage != nil,comparisonBounds.width>0 else { return }
        let point=convert(event.locationInWindow,from:nil), visible=comparisonBounds
        fraction=max(0,min(1,(point.x-visible.minX)/visible.width));onChange?(Double(fraction))
    }
    override func mouseDown(with event:NSEvent) { window?.makeFirstResponder(self);moveDivider(event) }
    override func mouseDragged(with event:NSEvent) { moveDivider(event) }
    override func keyDown(with event:NSEvent) {
        guard beforeImage != nil, event.keyCode==123 || event.keyCode==124 else { super.keyDown(with:event);return }
        fraction=max(0,min(1,fraction+(event.keyCode==123 ? -0.02:0.02)));onChange?(Double(fraction))
    }
}
