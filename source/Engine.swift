import AppKit
import CoreImage
import ImageIO
import CoreText
import UniformTypeIdentifiers

struct FXSettings: Codable, Equatable {
    var version = 12
    var finishAmount = 1.0
    var bypassedEffects = Set<FXEffect>()
    var style = 0
    var x = 0.76
    var y = 0.24 // Normalized from the TOP, matching the editor.
    var intensity = 0.0
    var size = 0.8
    var warmth = 0.65
    var rotation = 0.0
    var ghosts = 0.3
    var bloom = 0.0
    var bloomRadius = 0.025
    var bloomThreshold = 0.65
    var filmBlend = 1.0
    var exposure = 0.0
    var contrast = 1.0
    var blackLift = 0.0
    var rolloff = 0.0
    var saturation = 1.0
    var density = 0.0
    var skinBias = 0.0
    var temperature = 0.0
    var tint = 0.0
    var bleach = 0.0
    var shadowHue = 215.0
    var shadowAmount = 0.0
    var highlightHue = 40.0
    var highlightAmount = 0.0
    var toneBalance = 0.0
    var halation = 0.0
    var halationRadius = 0.006
    var halationThreshold = 0.7
    var grain = 0.0
    var grainSize = 1.0
    var grainChroma = 0.15
    var grainSeed = 42.0
    var vignette = 0.0
    var frameStyle = 0
    var frameWidth = 0.04
    var frameColor = 1
    var frameAspect = 0
    // Explicit canvas ratios fill the frame with a non-resampled centre crop.
    // Missing in older recipes: keep their expanded-canvas rendering on reopen.
    var frameAspectFill = true

    // v2 adds independently adjustable optical and print effects. Missing v1
    // fields retain their original rendering, including the old density curve.
    var densityModel = 2
    var densityDepth = 0.6
    var halationHue = 14.0
    var halationDiffusion = 0.3
    var ringWidth = 0.025
    var rayAmount = 0.5
    var leakAmount = 0.0
    var leakPosition = 0.12
    var leakWidth = 0.18
    var leakRotation = 0.0
    var leakWarmth = 0.85
    var frameCorner = 0.0
    var frameTexture = 0.2
    var frameWear = 0.0
    var frameOrientation = 0
    var frameMarks = true
    var frameCaption = "DUNKELKAMMER 400"
    var filmEdgeRoughness = 0.35
    var filmFog = 0.25
    var frameNumber = 1
    var frameRed = 0.56
    var frameGreen = 0.18
    var frameBlue = 0.19

    // v4: all additions default to a neutral, backwards-compatible state.
    var grainShadows = 1.0
    var grainMidtones = 1.0
    var grainHighlights = 1.0
    var negativeLook = 0
    var negativeAmount = 1.0
    var paperLook = 0
    var paperAmount = 1.0
    var printerCyan = 0.0
    var printerMagenta = 0.0
    var printerYellow = 0.0
    var colorMask = FXMask()
    var bloomMask = FXMask()
    var halationMask = FXMask()
    var scanLeft = 0.1
    var scanRight = 0.1
    var scanTop = 0.1
    var scanBottom = 0.1
    var scanRotation = 0
    var scanUsesAlpha = false
    var borderScan: FXBorderScan? = nil

    var subject = FXSubjectSettings()
    var snapshots = [FXLookSnapshot]()
    var flareLayers = [FXFlareLayer]()
    var primaryFlareName = "Flare 1"
    var primaryFlareEnabled = true
    var flareMask = FXMask()
    var motion = FXMotionSettings()
    var lensCharacter = FXLensCharacterSettings()
    var prism = FXPrismSettings()
    var optics = FXOpticsSettings()
    var wear = FXWearSettings()
    var linkedLight = FXLinkedLightSettings()

    init() {}
    private enum CodingKeys: String, CodingKey {
        case finishAmount, bypassedEffects, subject, snapshots, flareLayers, primaryFlareName, primaryFlareEnabled, flareMask, motion, lensCharacter, prism, optics, wear, linkedLight, skinBias, grainShadows, grainMidtones, grainHighlights, negativeLook, negativeAmount, paperLook, paperAmount, printerCyan, printerMagenta, printerYellow, colorMask, bloomMask, halationMask, scanLeft, scanRight, scanTop, scanBottom, scanRotation, scanUsesAlpha, borderScan, filmEdgeRoughness, filmFog, version, style, x, y, intensity, size, warmth, rotation, ghosts, bloom, bloomRadius, bloomThreshold, filmBlend, exposure, contrast, blackLift, rolloff, saturation, density, temperature, tint, bleach, shadowHue, shadowAmount, highlightHue, highlightAmount, toneBalance, halation, halationRadius, halationThreshold, grain, grainSize, grainChroma, grainSeed, vignette, frameStyle, frameWidth, frameColor, frameAspect, frameAspectFill, densityModel, densityDepth, halationHue, halationDiffusion, ringWidth, rayAmount, leakAmount, leakPosition, leakWidth, leakRotation, leakWarmth, frameCorner, frameTexture, frameWear, frameOrientation, frameMarks, frameCaption, frameNumber, frameRed, frameGreen, frameBlue
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        finishAmount = try c.decodeIfPresent(Double.self, forKey: .finishAmount) ?? 1
        bypassedEffects = try c.decodeIfPresent(Set<FXEffect>.self, forKey: .bypassedEffects) ?? []
        subject = try c.decodeIfPresent(FXSubjectSettings.self, forKey: .subject) ?? FXSubjectSettings()
        snapshots = try c.decodeIfPresent([FXLookSnapshot].self, forKey: .snapshots) ?? []
        flareLayers = try c.decodeIfPresent([FXFlareLayer].self, forKey: .flareLayers) ?? []
        primaryFlareName = try c.decodeIfPresent(String.self, forKey: .primaryFlareName) ?? "Flare 1"
        primaryFlareEnabled = try c.decodeIfPresent(Bool.self, forKey: .primaryFlareEnabled) ?? true
        flareMask = try c.decodeIfPresent(FXMask.self, forKey: .flareMask) ?? FXMask()
        motion = try c.decodeIfPresent(FXMotionSettings.self, forKey: .motion) ?? FXMotionSettings()
        lensCharacter = try c.decodeIfPresent(FXLensCharacterSettings.self, forKey: .lensCharacter) ?? FXLensCharacterSettings()
        prism = try c.decodeIfPresent(FXPrismSettings.self, forKey: .prism) ?? FXPrismSettings()
        optics = try c.decodeIfPresent(FXOpticsSettings.self, forKey: .optics) ?? FXOpticsSettings()
        wear = try c.decodeIfPresent(FXWearSettings.self, forKey: .wear) ?? FXWearSettings()
        linkedLight = try c.decodeIfPresent(FXLinkedLightSettings.self, forKey: .linkedLight) ?? FXLinkedLightSettings()
        skinBias = try c.decodeIfPresent(Double.self, forKey: .skinBias) ?? 0
        style = try c.decode(Int.self, forKey: .style)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        intensity = try c.decode(Double.self, forKey: .intensity)
        size = try c.decode(Double.self, forKey: .size)
        warmth = try c.decode(Double.self, forKey: .warmth)
        rotation = try c.decode(Double.self, forKey: .rotation)
        ghosts = try c.decode(Double.self, forKey: .ghosts)
        bloom = try c.decode(Double.self, forKey: .bloom)
        bloomRadius = try c.decode(Double.self, forKey: .bloomRadius)
        bloomThreshold = try c.decode(Double.self, forKey: .bloomThreshold)
        filmBlend = try c.decode(Double.self, forKey: .filmBlend)
        exposure = try c.decode(Double.self, forKey: .exposure)
        contrast = try c.decode(Double.self, forKey: .contrast)
        blackLift = try c.decode(Double.self, forKey: .blackLift)
        rolloff = try c.decode(Double.self, forKey: .rolloff)
        saturation = try c.decode(Double.self, forKey: .saturation)
        density = try c.decode(Double.self, forKey: .density)
        temperature = try c.decode(Double.self, forKey: .temperature)
        tint = try c.decode(Double.self, forKey: .tint)
        bleach = try c.decode(Double.self, forKey: .bleach)
        shadowHue = try c.decode(Double.self, forKey: .shadowHue)
        shadowAmount = try c.decode(Double.self, forKey: .shadowAmount)
        highlightHue = try c.decode(Double.self, forKey: .highlightHue)
        highlightAmount = try c.decode(Double.self, forKey: .highlightAmount)
        toneBalance = try c.decode(Double.self, forKey: .toneBalance)
        halation = try c.decode(Double.self, forKey: .halation)
        halationRadius = try c.decode(Double.self, forKey: .halationRadius)
        halationThreshold = try c.decode(Double.self, forKey: .halationThreshold)
        grain = try c.decode(Double.self, forKey: .grain)
        grainSize = try c.decode(Double.self, forKey: .grainSize)
        grainChroma = try c.decode(Double.self, forKey: .grainChroma)
        grainSeed = try c.decode(Double.self, forKey: .grainSeed)
        vignette = try c.decode(Double.self, forKey: .vignette)
        frameStyle = try c.decode(Int.self, forKey: .frameStyle)
        frameWidth = try c.decode(Double.self, forKey: .frameWidth)
        frameColor = try c.decode(Int.self, forKey: .frameColor)
        frameAspect = try c.decode(Int.self, forKey: .frameAspect)
        frameAspectFill = try c.decodeIfPresent(Bool.self, forKey: .frameAspectFill) ?? false
        densityModel = try c.decodeIfPresent(Int.self, forKey: .densityModel) ?? 0
        densityDepth = try c.decodeIfPresent(Double.self, forKey: .densityDepth) ?? 0.6
        halationHue = try c.decodeIfPresent(Double.self, forKey: .halationHue) ?? -1
        halationDiffusion = try c.decodeIfPresent(Double.self, forKey: .halationDiffusion) ?? 0
        ringWidth = try c.decodeIfPresent(Double.self, forKey: .ringWidth) ?? 0.025
        rayAmount = try c.decodeIfPresent(Double.self, forKey: .rayAmount) ?? 0.5
        leakAmount = try c.decodeIfPresent(Double.self, forKey: .leakAmount) ?? 0.0
        leakPosition = try c.decodeIfPresent(Double.self, forKey: .leakPosition) ?? 0.12
        leakWidth = try c.decodeIfPresent(Double.self, forKey: .leakWidth) ?? 0.18
        leakRotation = try c.decodeIfPresent(Double.self, forKey: .leakRotation) ?? 0.0
        leakWarmth = try c.decodeIfPresent(Double.self, forKey: .leakWarmth) ?? 0.85
        frameCorner = try c.decodeIfPresent(Double.self, forKey: .frameCorner) ?? 0.0
        frameTexture = try c.decodeIfPresent(Double.self, forKey: .frameTexture) ?? 0
        frameWear = try c.decodeIfPresent(Double.self, forKey: .frameWear) ?? 0.0
        frameOrientation = try c.decodeIfPresent(Int.self, forKey: .frameOrientation) ?? 0
        frameMarks = try c.decodeIfPresent(Bool.self, forKey: .frameMarks) ?? false
        // Preserve the historical caption when loading an older recipe without this field.
        frameCaption = try c.decodeIfPresent(String.self, forKey: .frameCaption) ?? "PRISMFX 400"
        filmEdgeRoughness = try c.decodeIfPresent(Double.self, forKey: .filmEdgeRoughness) ?? 0.35
        filmFog = try c.decodeIfPresent(Double.self, forKey: .filmFog) ?? 0.25
        frameNumber = try c.decodeIfPresent(Int.self, forKey: .frameNumber) ?? 1
        frameRed = try c.decodeIfPresent(Double.self, forKey: .frameRed) ?? 0.56
        frameGreen = try c.decodeIfPresent(Double.self, forKey: .frameGreen) ?? 0.18
        frameBlue = try c.decodeIfPresent(Double.self, forKey: .frameBlue) ?? 0.19
        grainShadows = try c.decodeIfPresent(Double.self, forKey: .grainShadows) ?? 1.0
        grainMidtones = try c.decodeIfPresent(Double.self, forKey: .grainMidtones) ?? 1.0
        grainHighlights = try c.decodeIfPresent(Double.self, forKey: .grainHighlights) ?? 1.0
        negativeLook = try c.decodeIfPresent(Int.self, forKey: .negativeLook) ?? 0
        negativeAmount = try c.decodeIfPresent(Double.self, forKey: .negativeAmount) ?? 1.0
        paperLook = try c.decodeIfPresent(Int.self, forKey: .paperLook) ?? 0
        paperAmount = try c.decodeIfPresent(Double.self, forKey: .paperAmount) ?? 1.0
        printerCyan = try c.decodeIfPresent(Double.self, forKey: .printerCyan) ?? 0.0
        printerMagenta = try c.decodeIfPresent(Double.self, forKey: .printerMagenta) ?? 0.0
        printerYellow = try c.decodeIfPresent(Double.self, forKey: .printerYellow) ?? 0.0
        colorMask = try c.decodeIfPresent(FXMask.self, forKey: .colorMask) ?? FXMask()
        bloomMask = try c.decodeIfPresent(FXMask.self, forKey: .bloomMask) ?? FXMask()
        halationMask = try c.decodeIfPresent(FXMask.self, forKey: .halationMask) ?? FXMask()
        scanLeft = try c.decodeIfPresent(Double.self, forKey: .scanLeft) ?? 0.1
        scanRight = try c.decodeIfPresent(Double.self, forKey: .scanRight) ?? 0.1
        scanTop = try c.decodeIfPresent(Double.self, forKey: .scanTop) ?? 0.1
        scanBottom = try c.decodeIfPresent(Double.self, forKey: .scanBottom) ?? 0.1
        scanRotation = try c.decodeIfPresent(Int.self, forKey: .scanRotation) ?? 0
        scanUsesAlpha = try c.decodeIfPresent(Bool.self, forKey: .scanUsesAlpha) ?? false
        borderScan = try c.decodeIfPresent(FXBorderScan.self, forKey: .borderScan)
    }

    func validated() throws -> FXSettings {
        guard (1...12).contains(version), (0...1).contains(finishAmount), FXFlareCatalog.styles.contains(where: { $0.id == style }),
              style <= 4 || version >= 7,
              [x,y,intensity,size,warmth,rotation,ghosts,bloom,bloomRadius].allSatisfy({ $0.isFinite }),
              (0...1).contains(x), (0...1).contains(y), (0...2).contains(intensity),
              (0.2...2).contains(size), (0...1).contains(warmth), (-180...180).contains(rotation),
              (0...1).contains(ghosts), (0...1).contains(bloom), (0.002...0.1).contains(bloomRadius),
              (0...1).contains(bloomThreshold), (0...1).contains(filmBlend), (-3...3).contains(exposure),
              (0.5...1.8).contains(contrast), (0...0.2).contains(blackLift), (0...1).contains(rolloff),
              (0...2).contains(saturation), (-1...1).contains(density), (-1...1).contains(temperature),
              (-1...1).contains(skinBias), (-1...1).contains(tint), (0...1).contains(bleach), (0...360).contains(shadowHue),
              (0...1).contains(shadowAmount), (0...360).contains(highlightHue), (0...1).contains(highlightAmount),
              (-1...1).contains(toneBalance), (0...1).contains(halation), (0.001...0.03).contains(halationRadius),
              (0...1).contains(halationThreshold), (0...1).contains(grain), (0.5...4).contains(grainSize),
              (0...1).contains(grainChroma), (0...9999).contains(grainSeed), (0...1).contains(vignette),
              (0...11).contains(frameStyle), (0...0.35).contains(frameWidth), (0...6).contains(frameColor),
              (0...5).contains(frameAspect), (0...2).contains(densityModel), (0...1).contains(densityDepth),
              (-1...360).contains(halationHue), (0...1).contains(halationDiffusion),
              (0.005...0.12).contains(ringWidth), (0...1).contains(rayAmount),
              (0...2).contains(leakAmount), (0...1).contains(leakPosition),
              (0.02...0.7).contains(leakWidth), (-90...90).contains(leakRotation), (0...1).contains(leakWarmth),
              (0...0.05).contains(frameCorner), (0...1).contains(frameTexture), (0...1).contains(frameWear),
              (0...1).contains(filmEdgeRoughness), (0...1).contains(filmFog),
              (0...2).contains(frameOrientation), (1...99).contains(frameNumber), frameCaption.count <= 48,
              (0...1).contains(frameRed), (0...1).contains(frameGreen), (0...1).contains(frameBlue)
        else { throw FXError.message("The effect settings are invalid or from an unsupported version.") }
        guard [grainShadows,grainMidtones,grainHighlights].allSatisfy({ (0...2).contains($0) }),
              (0...3).contains(negativeLook), (0...3).contains(paperLook),
              (0...1).contains(negativeAmount), (0...1).contains(paperAmount),
              [printerCyan,printerMagenta,printerYellow].allSatisfy({ (-1...1).contains($0) }),
              [scanLeft,scanRight,scanTop,scanBottom].allSatisfy({ (0...0.45).contains($0) }),
              (0...3).contains(scanRotation), frameStyle != 11 || borderScan != nil else {
            throw FXError.message("The film, grain or scanned-border settings are invalid.")
        }
        guard version>=8 || prism==FXPrismSettings() else { throw FXError.message("Prism effects require settings version 8 or later.") }
        guard version>=9 || (motion==FXMotionSettings() && lensCharacter==FXLensCharacterSettings() && optics.mode<=4) else { throw FXError.message("Shutter and vintage lens effects require settings version 9 or later.") }
        guard version>=10 || (snapshots.isEmpty && flareLayers.isEmpty && primaryFlareEnabled && primaryFlareName=="Flare 1" && flareMask==FXMask() && motion.path==FXShutterPath.line && motion.mode<=3) else {
            throw FXError.message("Snapshots, flare layers and drawn paths require Dunkelkammer 0.15 or later.")
        }
        guard snapshots.count<=8,flareLayers.count<=7,primaryFlareName.count<=48,
              Set(snapshots.map(\.id)).count==snapshots.count,
              Set(flareLayers.map(\.id)).count==flareLayers.count else {throw FXError.message("Too many looks or flare layers, or duplicate identifiers.")}
        guard version>=11 || subject==FXSubjectSettings() else {throw FXError.message("Subject-aware effects require Dunkelkammer 0.16 or later.")}
        guard version>=12 || (finishAmount==1 && bypassedEffects.isEmpty) else {throw FXError.message("Finish Amount and effect bypass require Dunkelkammer 0.17 or later.")}
        try subject.validate()
        try flareMask.validate()
        for layer in flareLayers {
            guard UUID(uuidString:layer.id) != nil,layer.name.count<=48 else {throw FXError.message("An invalid flare layer was saved.")}
            try layer.controls.validate()
        }
        for snapshot in snapshots {
            guard UUID(uuidString:snapshot.id) != nil,snapshot.name.count<=48,snapshot.settings.snapshots.isEmpty else {throw FXError.message("A snapshot is invalid or contains nested snapshots.")}
            _=try snapshot.settings.validated()
        }
        try motion.validate(); try lensCharacter.validate()
        try prism.validate(); try optics.validate(); try wear.validate(); try linkedLight.validate()
        try colorMask.validate(); try bloomMask.validate(); try halationMask.validate()
        if let scan=borderScan {
            guard scan.width>=16,scan.height>=16,scan.width<=16384,scan.height<=16384,
                  Double(scan.width)*Double(scan.height)<=40_000_000,
                  !scan.data.isEmpty,scan.data.count<=64*1024*1024 else { throw FXError.message("The saved border scan is too large or invalid.") }
        }
        return self
    }

    static func preset(_ style: Int) -> FXSettings {
        var p = FXSettings()
        p.style = style
        p.intensity = 0.65; p.bloom = 0.18
        if style == 1 { p.warmth = 0.05; p.ghosts = 0.18; p.bloom = 0.12 }
        if style == 2 { p.warmth = 0.75; p.ghosts = 0; p.intensity = 0.4; p.size = 1.2 }
        if style == 3 { p.warmth=0.82; p.ghosts=0.4; p.intensity=0.8; p.size=1.25 }
        if style == 4 { p.warmth=0.45; p.ghosts=0.2; p.intensity=0.7; p.size=1.15 }
        if style == 5 { p.warmth=0.5; p.ghosts=0.2; p.intensity=0.65 }
        if style == 6 { p.warmth=0.35; p.ghosts=0.15; p.intensity=0.55 }
        if style == 7 { p.warmth=0.7; p.ghosts=0.85; p.intensity=0.75 }
        if style == 8 { p.warmth=0.4; p.ghosts=0.2; p.intensity=0.8 }
        if style == 9 { p.warmth=0.95; p.ghosts=0.25; p.intensity=0.55 }
        if style == 10 { p.warmth=0.8; p.ghosts=0.05; p.intensity=0.5 }
        if style == 11 { p.warmth=0.45; p.ghosts=0.65; p.intensity=0.75 }
        if style == 12 { p.warmth=0.02; p.ghosts=0.2; p.intensity=0.65 }
        return p
    }

    static func look(_ index: Int) -> FXSettings {
        var p = FXSettings()
        switch index {
        case 1:
            p.contrast=1.08; p.blackLift=0.018; p.rolloff=0.3; p.density=0.2
            p.shadowHue=205; p.shadowAmount=0.18; p.highlightHue=42; p.highlightAmount=0.22
            p.bloom=0.16; p.halation=0.32; p.grain=0.22
        case 2:
            p.contrast=1.15; p.rolloff=0.4; p.saturation=0.86; p.density=0.28
            p.shadowHue=205; p.shadowAmount=0.34; p.highlightHue=34; p.highlightAmount=0.16
            p.halation=0.18; p.grain=0.17; p.vignette=0.12
        case 3:
            p.contrast=1.08; p.blackLift=0.055; p.rolloff=0.35; p.saturation=0
            p.bloom=0.12; p.grain=0.42; p.grainSize=1.4; p.grainChroma=0; p.vignette=0.2
        case 4: // Sun-circle and warm instant print from the reference board.
            p=look(1); p.style=3; p.intensity=0.7; p.size=1.3; p.warmth=0.85
            p.frameStyle=2; p.frameColor=2; p.frameWidth=0.065; p.frameTexture=0.5; p.frameWear=0.25
        case 5:
            p=look(1); p.halation=0.65; p.halationHue=7; p.halationRadius=0.004
            p.halationDiffusion=0.4; p.leakAmount=0.65; p.leakPosition=0.12; p.leakWidth=0.12
            p.frameStyle=4; p.frameColor=0; p.frameWidth=0.08; p.frameCorner=0.008; p.frameWear=0.4
        case 6:
            p=look(2); p.density=0.4; p.frameStyle=5; p.frameColor=3; p.frameWidth=0.18; p.frameAspect=2
        case 7:
            p=look(1); p.style=4; p.intensity=0.6; p.size=1.1; p.warmth=0.35
            p.bloom=0.3; p.frameStyle=3; p.frameColor=0; p.frameWidth=0.035; p.frameCorner=0.012
        case 8:
            p=look(1); p.frameStyle=6; p.frameColor=5; p.frameWidth=0.22; p.frameTexture=0.65
            p.saturation=0.72; p.grain=0.35
        default: break
        }
        return p
    }
}

enum FXError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(s) = self { return s }; return nil }
}

/// Original edits resolve a result back to its base; a finishing pass intentionally
/// treats the selected catalogue image (including previous effects) as its base.
/// Missing values in older recipes and queues retain the original-edit behaviour.
enum FXSourceMode: String, Codable { case original, finish }

struct FXBatchPhoto: Codable {
    let input: String
    let original: String
    var originalUUID: String?
}

struct FXJob: Decodable {
    let input: String
    let output: String
    let response: String
    let original: String
    var originalUUID: String? = nil
    var settingsPath: String? = nil
    var batchSettings: String? = nil
    var batchCount: String? = nil
    var batchPhotosPath: String? = nil
    var recoveryPath: String? = nil
    var finalSettingsPath: String? = nil
    var artifactID: String? = nil
    var sourceMode: FXSourceMode? = nil
}

struct FXRecipe: Codable {
    var application = "Dunkelkammer"
    var version = "0.15.0"
    var original: String
    var settings: FXSettings
    var artifactID: String? = nil
    var sourceMode: FXSourceMode? = nil
    var sourceQuality: FXSourceQuality? = nil
    var originalUUID: String? = nil
}


// Read the decoded image, not a thumbnail or an embedded camera JPEG.
struct FXSourceQuality: Codable, Equatable {
    let format: String
    let width: Int
    let height: Int
    let bitsPerComponent: Int
    let colorProfile: String

    static func inspect(_ url: URL, requireLightroomTIFF: Bool = false) throws -> FXSourceQuality {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw FXError.message("Could not inspect the full-resolution source image.")
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any]
        let compression = (props?[kCGImagePropertyTIFFDictionary] as? [CFString:Any])?[kCGImagePropertyTIFFCompression] as? Int
        if requireLightroomTIFF && ((type as String) != UTType.tiff.identifier || cg.bitsPerComponent != 16 ||
            cg.colorSpace?.model != .rgb || compression == 6 || compression == 7) {
            throw FXError.message("Lightroom must supply a full-resolution 16-bit RGB TIFF. This file does not meet that requirement. Launch Analogue Atelier again from Plug-in Extras.")
        }
        return FXSourceQuality(format:type as String,width:cg.width,height:cg.height,bitsPerComponent:cg.bitsPerComponent,
            colorProfile:(props?[kCGImagePropertyProfileName] as? String) ?? (cg.colorSpace?.name as String? ?? "Unspecified"))
    }
}

final class FXEngine {
    let subjects: FXSubjectEngine
    let lensMotion: FXLensMotionEngine
    let prism: FXPrismEngine
    let optical: FXOpticalEngine
    let features: FXFeatureEngine
    let context: CIContext
    let workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    let displaySpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let flareKernel: CIColorKernel
    let additionalFlares: FXAdditionalFlares
    private let finishKernel: CIColorKernel
    private let highlightKernel: CIColorKernel
    private let filmKernel: CIColorKernel
    private let halationKernel: CIColorKernel
    private let textureKernel: CIColorKernel
    private let addLightKernel: CIColorKernel
    private let leakKernel: CIColorKernel
    private let frameKernel: CIColorKernel
    private let filmBorderKernel: CIColorKernel

    init() throws {
        guard let finish = CIColorKernel(source: """
        kernel vec4 finishBlend(__sample original, __sample effect, float amount) {
            return mix(original, effect, amount);
        }
        """) else { throw FXError.message("Could not prepare Finish Amount blending.") }
        finishKernel = finish
        subjects = try FXSubjectEngine()
        additionalFlares = try FXAdditionalFlares()
        lensMotion = try FXLensMotionEngine()
        prism = try FXPrismEngine()
        optical = try FXOpticalEngine()
        features = try FXFeatureEngine()
        context = CIContext(options: [.workingColorSpace: workingSpace,
                                      .workingFormat: CIFormat.RGBAf, .cacheIntermediates: false])
        // Core Image's runtime kernel compiler keeps this build independent of full Xcode.
        // Kernels operate in linear light; the TIFF writer converts to the source profile.
        let source = """
        kernel vec4 flare(vec2 origin, vec2 dimensions, float scale, float gain,
                          vec3 tint, float rotation, float style, float ghostAmount, float ringWidth, float rayAmount) {
            vec2 p = destCoord();
            float unit = min(dimensions.x, dimensions.y);
            vec2 d = (p - origin) / (unit * scale);
            float r = length(d);
            float a = atan(d.y, d.x) + rotation;
            float halo = exp(-r*r/0.022) * 0.18 + exp(-r*r/0.0025) * 0.48;
            float core = exp(-r*r/0.00009) * 2.4;
            float rays = pow(abs(cos(a*6.0)), 48.0) * exp(-r/0.07) * 0.32;
            vec3 light = tint * (halo + core + rays);
            if (style > 0.5 && style < 1.5) {
                vec2 q = vec2(d.x*cos(rotation)-d.y*sin(rotation),
                              d.x*sin(rotation)+d.y*cos(rotation));
                float streak = exp(-q.y*q.y/0.000015) * exp(-abs(q.x)/0.36);
                float veil = exp(-q.y*q.y/0.0005) * exp(-q.x*q.x/0.17) * 0.1;
                light = tint * (streak * 1.5 + veil + halo*0.3 + core);
            }
            if (style > 1.5 && style < 2.5) {
                light = tint * (exp(-r*r/0.065)*0.26 + exp(-r*r/0.005)*0.65 + core*0.25);
            }
            vec2 axis = dimensions*0.5 - origin;
            if (style > 2.5 && style < 3.5) {
                // An off-axis circle, with a broken, softly coloured optical rim.
                vec2 center = origin + axis*0.85;
                vec2 rd = (p-center)/(unit*scale);
                float rr = length(rd);
                float theta = atan(rd.y,rd.x)+rotation;
                float radius = 0.26;
                float edge = exp(-pow((rr-radius)/ringWidth,2.0));
                float fringe = exp(-pow((rr-radius-ringWidth*0.7)/(ringWidth*0.65),2.0));
                float uneven = 0.65+0.25*cos(theta*3.0+1.2)+0.1*cos(theta*19.0);
                light = tint*(halo+core+edge*uneven*0.24 + exp(-rr*rr/0.10)*0.025);
                light += vec3(0.25,0.48,0.7)*fringe*0.035;
                light += tint*rays*rayAmount*2.0;
            }
            if (style > 3.5) {
                // Curved spectral streaks characteristic of prism / vintage glass.
                vec2 q = vec2(d.x*cos(rotation)-d.y*sin(rotation), d.x*sin(rotation)+d.y*cos(rotation));
                float bend = q.x + 0.32*q.y*q.y;
                float envelope = exp(-q.y*q.y/0.36);
                vec3 bands = vec3(exp(-pow((bend+0.027)/0.014,2.0)),
                                  exp(-pow(bend/0.011,2.0)), exp(-pow((bend-0.023)/0.013,2.0)));
                light = bands*envelope*0.18 + tint*(halo*0.7+core*0.35);
                light += tint*exp(-bend*bend/0.004)*envelope*0.04;
            }
            vec2 g1 = (p - (origin + axis*1.35))/(unit*scale);
            vec2 g2 = (p - (origin + axis*1.85))/(unit*scale);
            vec2 g3 = (p - (origin + axis*2.35))/(unit*scale);
            float r1 = length(g1); float r2 = length(g2); float r3 = length(g3);
            float disc1 = (1.0-smoothstep(0.042,0.049,r1))*0.035 + exp(-pow((r1-0.046)/0.003,2.0))*0.045;
            float disc2 = (1.0-smoothstep(0.073,0.089,r2))*0.018 + exp(-pow((r2-0.080)/0.007,2.0))*0.022;
            float disc3 = exp(-r3*r3/0.0006)*0.05;
            float separation = smoothstep(0.02, 0.18, length(axis)/unit);
            light += ghostAmount * separation * (vec3(0.35,0.85,0.55)*disc1 + vec3(0.65,0.35,0.95)*disc2 + tint*disc3);
            return vec4(light * gain, 1.0);
        }
        """
        guard let f = CIColorKernel(source: source), let h = CIColorKernel(source: """
        kernel vec4 highlights(__sample p, float threshold) {
            float luminance = dot(p.rgb, vec3(0.2126, 0.7152, 0.0722));
            float mask = smoothstep(threshold*threshold, threshold*threshold + 0.22, luminance);
            return vec4(p.rgb * mask, p.a);
        }
        """) else { throw FXError.message("This Mac could not initialize the effects renderer.") }
        flareKernel = f
        highlightKernel = h
        guard let film = CIColorKernel(source: """
        kernel vec4 film(__sample p, vec4 tone, vec4 color, vec4 balance,
                         vec4 shadows, vec4 highlights, float splitBalance, float blend) {
            vec3 rgb = p.rgb * pow(2.0, tone.x);
            rgb *= vec3(1.0+balance.x*0.15, 1.0+balance.y*0.1, 1.0-balance.x*0.15);
            vec3 c = sqrt(max(rgb, vec3(0.0)));
            c = max(vec3(0.0), (c-0.4)*tone.y+0.4);
            c = c/(vec3(1.0)+tone.w*max(c-0.7,vec3(0.0)));
            c = c*(1.0-tone.z) + tone.z;
            float luma = dot(c, vec3(0.2126,0.7152,0.0722));
            float hi = smoothstep(0.18+splitBalance*0.2,0.82+splitBalance*0.2,luma);
            c += (shadows.rgb - dot(shadows.rgb,vec3(0.2126,0.7152,0.0722))) * shadows.a*(1.0-hi)*0.22;
            c += (highlights.rgb - dot(highlights.rgb,vec3(0.2126,0.7152,0.0722))) * highlights.a*hi*0.22;
            c = mix(vec3(luma), c, color.x);
            float chroma = max(c.r,max(c.g,c.b))-min(c.r,min(c.g,c.b));
            if (balance.z < 0.5) {
                c *= 1.0 - color.y*chroma*0.35; // Exact v1 recipe compatibility.
            } else if (balance.z < 1.5) {
                // v0.3 density changes luminance according to saturation, not exposure.
                // A scalar gain preserves channel ratios/hue; greys are invariant.
                float peak = max(max(c.r,c.g),c.b);
                float purity = clamp(chroma/max(peak,0.00001),0.0,1.0);
                float bright = smoothstep(0.45,1.0,luma);
                float depth = mix(1.0-bright,1.0,balance.w);
                float weight = smoothstep(0.02,0.85,purity)*depth;
                c *= pow(2.0,-color.y*weight*0.85);
            } else if (color.y != 0.0) {
                // Richness: original subtractive-saturation response weighted toward
                // existing colour purity. This implements the documented interaction,
                // not Blackmagic's unpublished algorithm or underlying film look.
                vec3 positive=max(c,vec3(0.0));
                float peak=max(positive.r,max(positive.g,positive.b));
                float low=min(positive.r,min(positive.g,positive.b));
                float span=peak-low;
                float purity=span/max(peak,0.00001);
                float qualified=smoothstep(0.12,0.80,purity);
                float weight=qualified*qualified;
                if (weight > 0.0 && span > 0.00001) {
                    // A bounded saturation curve avoids channel clipping at the
                    // saturated end; a hue line preserves hue as saturation changes.
                    float strength=color.y*weight;
                    float factor=pow(2.0,strength*1.8);
                    float saturated=purity*factor/(1.0+purity*max(factor-1.0,0.0));
                    vec3 hue=(positive-low)/span;
                    float newPeak=peak;
                    if (strength >= 0.0) {
                        newPeak=peak*pow(2.0,-strength*0.50);
                    } else {
                        // Lift toward available SDR headroom while pulling colour
                        // back, so negative richness does not blow out bright colours.
                        newPeak=peak+max(1.0-peak,0.0)*(1.0-pow(2.0,strength*0.50));
                    }
                    c=(vec3(1.0-saturated)+hue*saturated)*newPeak;
                }
            }
            vec3 bleach = mix(c,vec3(dot(c,vec3(0.2126,0.7152,0.0722))),0.75);
            bleach = max(vec3(0.0),(bleach-0.4)*1.2+0.4);
            c = mix(c,bleach,color.z);
            c = max(c,vec3(0.0));
            return vec4(mix(p.rgb,c*c,blend),p.a);
        }
        """), let hal = CIColorKernel(source: """
        kernel vec4 halation(__sample base, __sample broad, __sample sharp, __sample diffuse, float amount, vec3 tint, float spread) {
            vec3 spill = max(broad.rgb - sharp.rgb, vec3(0.0));
            float dark = 1.0-smoothstep(0.25,0.95,dot(base.rgb,vec3(0.2126,0.7152,0.0722)));
            float halo = dot(spill,vec3(0.2126,0.7152,0.0722))*amount*dark;
            float soft = dot(max(diffuse.rgb-sharp.rgb,vec3(0.0)),vec3(0.2126,0.7152,0.0722))*amount*dark;
            return vec4(base.rgb+tint*(halo*1.8+soft*spread*1.2),base.a);
        }
        """), let texture = CIColorKernel(source: """
        kernel vec4 texture(__sample p, vec2 dims, vec4 grain, float vignette, vec3 tonalGrain) {
            vec2 uv = destCoord()/dims;
            vec2 cell = floor(destCoord()/max(0.5,min(dims.x,dims.y)/2000.0*grain.y));
            float n = fract(sin(dot(cell+grain.w,vec2(12.9898,78.233)))*43758.5453)-0.5;
            float n2 = fract(sin(dot(cell+grain.w+17.0,vec2(39.346,11.135)))*24634.6345)-0.5;
            float n3 = fract(sin(dot(cell+grain.w+53.0,vec2(17.23,97.4)))*56445.234)-0.5;
            vec3 noise = mix(vec3(n),vec3(n,n2,n3),grain.z);
            vec3 c = sqrt(max(p.rgb,vec3(0.0)));
            float luma = dot(c,vec3(0.2126,0.7152,0.0722));
            float mid = 0.25+0.75*exp(-pow((luma-0.45)/0.4,2.0));
            float gain=1.0;
            if (tonalGrain.x != 1.0 || tonalGrain.y != 1.0 || tonalGrain.z != 1.0) {
                float shadows=1.0-smoothstep(0.15,0.50,luma);
                float highlights=smoothstep(0.55,0.90,luma);
                gain=shadows*tonalGrain.x+(1.0-shadows-highlights)*tonalGrain.y+highlights*tonalGrain.z;
            }
            c = max(vec3(0.0),c+noise*grain.x*0.13*mid*gain);
            float falloff = smoothstep(0.2,0.72,length(uv-0.5));
            return vec4(c*c*pow(2.0,-2.0*vignette*falloff),p.a);
        }
        """) else { throw FXError.message("Could not initialize the film-effects renderer.") }
        filmKernel = film; halationKernel = hal; textureKernel = texture
        guard let add = CIColorKernel(source: """
        kernel vec4 addLight(__sample base, __sample light) {
            return vec4(base.rgb + light.rgb*base.a, base.a);
        }
        """) else { throw FXError.message("Could not initialize light compositing.") }
        addLightKernel = add
        guard let leak=CIColorKernel(source:"""
        kernel vec4 leak(vec2 dims, vec4 controls, float warmth) {
            vec2 uv=destCoord()/dims;
            float c=cos(controls.w); float s=sin(controls.w);
            vec2 q=vec2((uv.x-0.5)*c-(uv.y-0.5)*s,(uv.x-0.5)*s+(uv.y-0.5)*c)+0.5;
            float center=controls.y+0.008*sin(q.y*12.0)+0.014*sin(q.y*3.7+1.0);
            float d=(q.x-center)/controls.z;
            float broad=exp(-d*d*2.2);
            float core=exp(-pow((d-0.12)/0.22,2.0));
            float lip=exp(-pow((abs(d)-0.72)/0.10,2.0));
            float vertical=0.7+0.3*cos(q.y*4.2+0.4);
            vec3 red=mix(vec3(0.28,0.14,0.8),vec3(1.0,0.045,0.008),warmth);
            vec3 gold=mix(vec3(0.32,0.65,1.0),vec3(1.0,0.68,0.12),warmth);
            vec3 light=red*broad*0.6+gold*core*0.48+vec3(1.0,0.16,0.035)*lip*0.09;
            return vec4(light*controls.x*vertical,1.0);
        }
        """), let frame=CIColorKernel(source:"""
        kernel vec4 frame(__sample p, vec4 photo, vec4 look, vec3 paper, float vertical) {
            vec2 pos=destCoord();
            float unit=min(photo.z,photo.w);
            vec2 center=photo.xy+photo.zw*0.5;
            float radius=unit*look.y;
            vec2 q=abs(pos-center)-(photo.zw*0.5-radius);
            float dist=length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-radius;
            float irregular=(sin(pos.x/unit*330.0)+sin(pos.y/unit*427.0)+sin((pos.x+pos.y)/unit*817.0))*unit*0.00065*look.w;
            float inside=1.0-smoothstep(-0.5,0.5,dist+irregular);
            bool inRect=pos.x>=photo.x && pos.x<photo.x+photo.z && pos.y>=photo.y && pos.y<photo.y+photo.w;
            // The flattened sample contains the photo inside the rectangle, paper outside.
            // Use a colour-managed constant only for tiny rounded / distressed corners.
            vec3 backing=inRect ? paper : p.rgb;
            vec2 grainCell=floor(pos/max(0.5,unit/1800.0));
            float grain=fract(sin(dot(grainCell,vec2(12.9898,78.233)))*43758.5453)-0.5;
            float fibers=sin(pos.y/unit*2100.0+sin(pos.x/unit*125.0))*0.5;
            backing=max(vec3(0.0),backing*(1.0+look.z*(grain*0.07+fibers*0.012)));
            float edge=exp(-abs(dist)/max(1.0,unit*0.004));
            backing *= 1.0-look.w*edge*0.28;
            if (look.x > 4.5 && look.x < 5.5) { // Gallery mat: a fine black keyline around the print.
                float line=1.0-smoothstep(unit*0.003,unit*0.004,dist);
                backing=mix(backing,vec3(0.006),line);
            }
            if (look.x > 3.5 && look.x < 4.5) {
                float along=vertical > 0.5 ? pos.y-photo.y : pos.x-photo.x;
                float across=vertical > 0.5 ? abs(pos.x-center.x)-photo.z*0.5 : abs(pos.y-center.y)-photo.w*0.5;
                float pitch=unit*0.062;
                vec2 hole=vec2(abs(mod(along+pitch*0.5,pitch)-pitch*0.5)-unit*0.017,
                                abs(across-unit*0.05)-unit*0.014);
                float hd=length(max(hole,vec2(0.0)))+min(max(hole.x,hole.y),0.0)-unit*0.003;
                float perforation=1.0-smoothstep(-0.5,0.5,hd);
                float lengthLimit=vertical > 0.5 ? photo.w : photo.z;
                float valid=step(0.0,along)*step(along,lengthLimit);
                backing=mix(backing,vec3(0.68,0.64,0.53)*(1.0+grain*0.08),perforation*valid);
            }
            vec3 composed=inside >= 1.0 ? p.rgb : mix(backing,p.rgb,inside);
            if (look.x > 5.5) {
                float rim=(1.0-inside)*(1.0-smoothstep(unit*0.004,unit*0.006,dist));
                composed=mix(composed,vec3(0.84,0.80,0.68),rim);
                vec2 t1=(pos-vec2(photo.x+unit*0.018,photo.y+photo.w+unit*0.008))/unit;
                vec2 t2=(pos-vec2(photo.x+photo.z-unit*0.015,photo.y-unit*0.008))/unit;
                vec2 a=vec2(t1.x*0.985-t1.y*0.174,t1.x*0.174+t1.y*0.985);
                vec2 b=vec2(t2.x*0.94+t2.y*0.342,-t2.x*0.342+t2.y*0.94);
                float jag=sin(pos.y/unit*3700.0)*0.0015;
                float ta=(1.0-smoothstep(0.10+jag,0.102+jag,abs(a.x)))*(1.0-smoothstep(0.025,0.026,abs(a.y)));
                float tb=(1.0-smoothstep(0.10+jag,0.102+jag,abs(b.x)))*(1.0-smoothstep(0.025,0.026,abs(b.y)));
                float tape=max(ta,tb);
                composed=mix(composed,vec3(0.69,0.59,0.37)*(1.0+grain*0.09),tape*0.76);
            }
            return vec4(composed,1.0);
        }
        """) else { throw FXError.message("Could not initialize light leaks and film frames.") }
        leakKernel=leak; frameKernel=frame
        guard let filmBorder=CIColorKernel(source:"""
        kernel vec4 filmBorder(__sample p, vec4 photo, vec4 look, vec4 stock, vec3 paper, float vertical) {
            vec2 pos=destCoord();
            float unit=min(photo.z,photo.w);
            vec2 center=photo.xy+photo.zw*0.5;
            float radius=unit*look.y;
            vec2 q=abs(pos-center)-(photo.zw*0.5-radius);
            float dist=length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-radius;
            // A milled gate has correlated, fine irregularity rather than a sine-wave edge.
            float along=vertical > 0.5 ? pos.y-photo.y : pos.x-photo.x;
            float alongLength=vertical > 0.5 ? photo.w : photo.z;
            float gauge=vertical > 0.5 ? photo.z : photo.w;
            float signedAcross=vertical > 0.5 ? pos.x-center.x : pos.y-center.y;
            float across=abs(signedAcross)-gauge*0.5;
            float n=sin(pos.x/unit*271.0+sin(pos.y/unit*317.0))*0.45
                +sin(pos.y/unit*811.0+sin(pos.x/unit*223.0))*0.3
                +sin((pos.x+pos.y)/unit*1871.0)*0.15;
            float irregular=look.x < 9.5 ? (0.55+n)*unit*0.0022*stock.x : 0.0;
            float inside=1.0-smoothstep(-0.5,0.5,dist+irregular);
            vec2 cell=floor(pos/max(0.6,unit/1900.0));
            float grain=fract(sin(dot(cell,vec2(12.9898,78.233)))*43758.5453)-0.5;
            float clouds=0.5+0.25*sin(along/unit*11.0+sin(across/unit*17.0))+0.25*sin(along/unit*37.0+1.2);
            float edgeGlow=exp(-max(dist,0.0)/max(1.0,unit*0.025));
            vec3 backing;
            if (look.x < 9.5) {
                // Dense developed rebate with a subtle orange/brown film base.
                backing=max(paper,vec3(0.0028,0.0018,0.0013));
                backing+=stock.y*vec3(0.050,0.016,0.0045)*(clouds*0.65+edgeGlow*0.35);
                backing*=1.0+look.z*grain*0.35;
                // Fine abrasion lies on the rebate only; photo detail stays floating-point.
                float abrasion=pow(max(0.0,sin(pos.x/unit*3901.0+sin(pos.y/unit*102.0))),80.0)
                    *pow(clouds,5.0)*look.w;
                backing+=vec3(0.10,0.065,0.032)*abrasion;
                if (look.x < 7.5) {
                    // KS-like rounded perforations. Dimensions are proportional to the
                    // aperture: 4.75 mm pitch, 1.98 x 2.79 mm holes, 24 mm image height.
                    float pitch=gauge*4.75/24.0;
                    vec2 hole=vec2(abs(mod(along-alongLength*0.5,pitch)-pitch*0.5)-gauge*0.99/24.0,
                        abs(across-gauge*3.5/24.0)-gauge*1.395/24.0);
                    float corner=gauge*0.30/24.0;
                    vec2 h=hole+corner;
                    float hd=length(max(h,vec2(0.0)))+min(max(h.x,h.y),0.0)-corner;
                    float clear=1.0-smoothstep(-0.5,0.5,hd);
                    float valid=step(-unit*0.03,along)*step(along,alongLength+unit*0.03);
                    vec3 scanner=vec3(0.72,0.70,0.65)*(1.0+grain*look.z*0.035);
                    float lip=exp(-abs(hd)/max(0.6,unit*0.0008));
                    backing=mix(backing,scanner,clear*valid);
                    backing*=1.0-lip*valid*0.12;
                } else if (look.x < 8.5) {
                    // Small exposed registration chevrons, no sprockets on roll film.
                    float chevron=1.0-smoothstep(unit*0.001,unit*0.002,
                        abs(across-unit*0.026)+abs(along-alongLength*0.67)*0.65-unit*0.009);
                    backing=mix(backing,vec3(0.34,0.17,0.055),chevron*step(0.0,signedAcross));
                } else {
                    // Two sheet-film identification notches cut into the upper rebate.
                    float margin=vertical > 0.5 ? stock.z-photo.x-photo.z : stock.w-photo.y-photo.w;
                    vec2 notch1=vec2(along-alongLength+unit*0.075,across-margin);
                    vec2 notch2=vec2(along-alongLength+unit*0.105,across-margin);
                    float nd=min(length(notch1),length(notch2))-unit*0.009;
                    float cut=(1.0-smoothstep(-0.5,0.5,nd))*step(0.0,signedAcross);
                    backing=mix(backing,vec3(0.72,0.70,0.65),cut);
                }
            } else {
                // Neutral moulded slide mount with a recessed, black aperture bevel.
                backing=paper*(1.0+grain*look.z*0.06);
                float bevel=1.0-smoothstep(unit*0.007,unit*0.013,dist);
                backing=mix(backing,vec3(0.007,0.006,0.005),bevel);
                float ridge=exp(-abs(dist-unit*0.032)/max(0.7,unit*0.001));
                backing*=1.0-ridge*0.08;
                float scuff=pow(max(0.0,sin((pos.x+pos.y*0.2)/unit*1780.0)),60.0);
                backing*=1.0-look.w*scuff*0.08;
            }
            return vec4(inside >= 1.0 ? p.rgb : mix(backing,p.rgb,inside),1.0);
        }
        """) else { throw FXError.message("Could not initialize photographic film borders.") }
        filmBorderKernel=filmBorder

    }

    func load(_ url: URL) throws -> CIImage {
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              !image.extent.isEmpty, !image.extent.isInfinite else {
            throw FXError.message("Could not read this image. Use a TIFF, JPEG or PNG, or launch from Lightroom.")
        }
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    func previewSource(_ image: CIImage, edge: CGFloat = 1500) -> CIImage {
        let s = min(1, edge / max(image.extent.width, image.extent.height))
        // Clamp before resampling so the preview never pulls transparent pixels
        // into its outer rows. Crop back to the intended finite output extent.
        let target=image.extent.applying(CGAffineTransform(scaleX:s,y:s))
        return image.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: s, kCIInputAspectRatioKey: 1]).cropped(to:target)
    }

    func render(_ image: CIImage, settings raw: FXSettings, identity: String = "") throws -> CIImage {
        let saved = try raw.validated()
        let image = Self.frameSource(image,settings:saved)
        guard saved.hasEnabledFinish else { return try frame(image,settings:saved) }
        var s = saved.applyingBypasses
        if s.linkedLight.enabled { s = try optical.resolveLight(image, settings:s, engine:self) }
        let bounds = image.extent
        let unit = min(bounds.width, bounds.height)
        let subjectMask = try subjects.mask(s.subject,bounds:bounds)
        var result = image
        if s.filmBlend > 0 && (s.exposure != 0 || s.contrast != 1 || s.blackLift != 0 || s.rolloff != 0 ||
            s.saturation != 1 || s.density != 0 || s.temperature != 0 || s.tint != 0 || s.bleach != 0 ||
            s.shadowAmount != 0 || s.highlightAmount != 0) {
            func hue(_ degrees: Double, _ amount: Double) -> CIVector {
                let color = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
                let h = NSColor(calibratedHue: degrees/360, saturation: 1, brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? color
                return CIVector(x: h.redComponent, y: h.greenComponent, z: h.blueComponent, w: amount)
            }
            guard let film = filmKernel.apply(extent: bounds, arguments: [result,
                CIVector(x: s.exposure, y: s.contrast, z: s.blackLift, w: s.rolloff),
                CIVector(x: s.saturation, y: s.density, z: s.bleach, w: 0),
                CIVector(x: s.temperature, y: s.tint, z: Double(s.densityModel), w: s.densityDepth),
                hue(s.shadowHue,s.shadowAmount), hue(s.highlightHue,s.highlightAmount), s.toneBalance,s.filmBlend])
            else { throw FXError.message("Film-color rendering failed.") }
            result = film
        }
        result = try features.skin(result,settings:s)
        result = try features.color(result,settings:s)
        result = try features.blend(image,result,mask:s.colorMask)
        result = try subjects.blend(image,result,mask:subjectMask,target:s.subject.color)
        let beforeLens=result
        var opticalSettings=s
        if subjectMask != nil && s.subject.lens != 0 {opticalSettings.optics.focus=0}
        var lensSettings=opticalSettings.optics
        if lensSettings.mode==5 {
            result=try lensMotion.character(result,settings:opticalSettings)
            lensSettings.mode=0
        }
        result = try optical.lens(result, settings:lensSettings,focusAspect:s.lensCharacter.focusAspect)
        result = try subjects.blend(beforeLens,result,mask:subjectMask,target:s.subject.lens)
        let beforeMotion=result
        var motionSettings=s
        if subjectMask != nil && s.subject.motion != 0 {motionSettings.motion.protection=0}
        result = try lensMotion.motion(result,settings:motionSettings)
        result = try subjects.blend(beforeMotion,result,mask:subjectMask,target:s.subject.motion)
        let beforePrism=result
        result = try prism.render(result, settings:s.prism)
        result = try subjects.blend(beforePrism,result,mask:subjectMask,target:s.subject.prism)
        if s.halation > 0 {
            guard let sharp = highlightKernel.apply(extent: bounds, arguments: [result,s.halationThreshold]) else {
                throw FXError.message("Halation highlight selection failed.")
            }
            let blur = sharp.clampedToExtent().applyingGaussianBlur(sigma: unit*s.halationRadius).cropped(to: bounds)
            let diffuse = s.halationDiffusion > 0 ? sharp.clampedToExtent()
                .applyingGaussianBlur(sigma:unit*s.halationRadius*3.5).cropped(to:bounds) : blur
            let tint: CIVector
            if s.halationHue < 0 { tint=CIVector(x:1,y:0.16,z:0.025) }
            else {
                let h=NSColor(srgbRed:1,green:1,blue:1,alpha:1)
                let c=NSColor(calibratedHue:s.halationHue/360,saturation:0.975,brightness:1,alpha:1).usingColorSpace(.sRGB) ?? h
                tint=CIVector(x:c.redComponent,y:c.greenComponent,z:c.blueComponent)
            }
            guard let hal = halationKernel.apply(extent: bounds, arguments: [result,blur,sharp,diffuse,s.halation,tint,s.halationDiffusion]) else {
                throw FXError.message("Halation rendering failed.")
            }
            result = try subjects.blend(result,features.blend(result,hal,mask:s.halationMask),mask:subjectMask,target:s.subject.halation)
        }
        if s.bloom > 0 {
            guard let bright = highlightKernel.apply(extent: bounds, arguments: [result,s.bloomThreshold]) else {
                throw FXError.message("The bloom renderer failed.")
            }
            let blur = bright.clampedToExtent().applyingGaussianBlur(sigma: unit * s.bloomRadius)
                .cropped(to: bounds).applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: s.bloom, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: s.bloom, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: s.bloom, w: 0)])
            guard let blended = addLightKernel.apply(extent:bounds,arguments:[result,blur]) else {
                throw FXError.message("Bloom compositing failed.")
            }
            result = try subjects.blend(result,features.blend(result,blended,mask:s.bloomMask),mask:subjectMask,target:s.subject.bloom)
        }
        let beforeLight=result
        if s.primaryFlareEnabled && s.intensity > 0 {
            let flare = try flareLayer(bounds:bounds,settings:s)
            guard let blended = addLightKernel.apply(extent:bounds,arguments:[result,flare]) else {
                throw FXError.message("Flare compositing failed.")
            }
            result = try features.blend(result,blended,mask:s.flareMask)
        }
        for layer in s.flareLayers where layer.enabled {
            let light=try optical.resolveLight(image,settings:layer.controls.settings,engine:self)
            guard light.intensity>0 else {continue}
            let flare=try flareLayer(bounds:bounds,settings:light)
            guard let blended=addLightKernel.apply(extent:bounds,arguments:[result,flare]) else {throw FXError.message("Flare layer compositing failed.")}
            result=try features.blend(result,blended,mask:layer.controls.mask)
        }
        if s.leakAmount > 0 {
            guard let leak=leakKernel.apply(extent:bounds,arguments:[CIVector(x:bounds.width,y:bounds.height),
                CIVector(x:s.leakAmount,y:s.leakPosition,z:s.leakWidth,w:s.leakRotation * .pi/180),s.leakWarmth]),
                  let blended=addLightKernel.apply(extent:bounds,arguments:[result,leak]) else {
                throw FXError.message("Light leak rendering failed.")
            }
            result=blended
        }
        result = try subjects.blend(beforeLight,result,mask:subjectMask,target:s.subject.light)
        result = try optical.wear(result, settings:s.wear, identity:identity)
        if s.grain > 0 || s.vignette > 0 {
            guard let textured = textureKernel.apply(extent: bounds, arguments: [result,
                CIVector(x: bounds.width,y: bounds.height), CIVector(x:s.grain,y:s.grainSize,z:s.grainChroma,w:s.grainSeed),s.vignette,CIVector(x:s.grainShadows,y:s.grainMidtones,z:s.grainHighlights)])
            else { throw FXError.message("Grain and vignette rendering failed.") }
            result = textured
        }
        // Blend in floating-point linear light before framing. Avoid a mix node
        // at 100% so existing recipes keep their exact previous rendering.
        if saved.finishAmount < 1 {
            guard let mixed=finishKernel.apply(extent:bounds,arguments:[image,result,saved.finishAmount]) else {
                throw FXError.message("Finish Amount blending failed.")
            }
            result=mixed
        }
        return try frame(result.cropped(to: bounds), settings:saved)
    }

    // Framing the untouched source identically keeps the comparison registered,
    // including imported scans whose irregular edges overlap the photograph.
    func frame(_ image: CIImage, settings s: FXSettings) throws -> CIImage {
        let image=Self.frameSource(image,settings:s)
        let bounds=image.extent
        var result=image
        if s.frameStyle == 11 { return try features.frame(result,settings:s) }
        if s.frameStyle != 0 {
            let layout = Self.frameLayout(bounds:bounds,settings:s)
            let canvas = layout.canvas
            let color = Self.frameColor(s)
            let backing=CIImage(color:color).cropped(to:canvas)
            result=try features.placePhoto(result,photo:layout.photo,canvas:canvas,backing:backing)
            let photo=layout.photo
            let vertical = Self.verticalFrame(bounds:bounds,settings:s)
            var frameArguments: [Any] = [result,
                CIVector(x:photo.minX,y:photo.minY,z:photo.width,w:photo.height),
                CIVector(x:Double(s.frameStyle),y:s.frameCorner,z:s.frameTexture,w:s.frameWear)]
            if s.frameStyle >= 7 { frameArguments.append(CIVector(x:s.filmEdgeRoughness,y:s.filmFog,z:canvas.width,w:canvas.height)) }
            frameArguments += [Self.linearFrameColor(s), vertical ? 1.0 : 0.0]
            let kernel = s.frameStyle >= 7 ? filmBorderKernel : frameKernel
            guard let framed=kernel.apply(extent:canvas,arguments:frameArguments) else {
                throw FXError.message("Frame rendering failed.")
            }
            result=framed
            if (s.frameStyle == 3 || s.frameStyle == 4 || s.frameStyle >= 7) && s.frameMarks {
                result=try addEdgeMarkings(result,photo:photo,settings:s,vertical:vertical)
            }
        }
        return result
    }

    static let frameAspectRatios: [CGFloat] = [0,1,4/5,3/2,16/9,2.39]

    static func frameCropRect(bounds: CGRect, settings s: FXSettings) -> CGRect {
        guard (1...10).contains(s.frameStyle), s.frameAspectFill,
              frameAspectRatios.indices.contains(s.frameAspect), s.frameAspect > 0 else { return bounds }
        let ratio=frameAspectRatios[s.frameAspect]
        var natural=s
        // Hold the requested edge direction while solving the crop, especially
        // at square canvases where 35mm's unequal rebates could flip direction.
        natural.frameOrientation=verticalFrame(bounds:bounds,settings:s) ? 2:1
        func error(_ width:CGFloat,_ height:CGFloat)->CGFloat {
            let layout=naturalFrameLayout(bounds:CGRect(x:0,y:0,width:width,height:height),settings:natural,applyAspect:false)
            return layout.canvas.width-ratio*layout.canvas.height
        }
        let delta=error(bounds.width,bounds.height)
        // Whole-pixel padding/crop rounding can leave at most two canvas pixels.
        // This tolerance also makes repeated calls on an already-cropped source
        // idempotent: detection, preview, framing and export share one crop.
        guard abs(delta)>2*max(1,ratio) else {return bounds}
        var width=bounds.width,height=bounds.height
        var lower:CGFloat=1,upper=delta>0 ? width:height
        for _ in 0..<48 {
            let middle=(lower+upper)/2
            let value=delta>0 ? error(middle,height):error(width,middle)
            if (delta>0 && value>0) || (delta<0 && value<0) {upper=middle}
            else {lower=middle}
        }
        // Rounding padding and dimensions creates small jumps in the ratio.
        // Choose the best whole-pixel crop beside the continuous solution.
        let centre=(lower+upper)/2,limit=delta>0 ? width:height
        var best=limit,bestError=abs(delta)
        for offset in -3...3 {
            let candidate=min(limit,max(1,floor(centre)+CGFloat(offset)))
            let score=abs(delta>0 ? error(candidate,height):error(width,candidate))
            if score<bestError || (score==bestError && candidate>best) {best=candidate;bestError=score}
        }
        if delta>0 {width=best} else {height=best}
        return CGRect(x:bounds.minX+floor((bounds.width-width)/2),
                      y:bounds.minY+floor((bounds.height-height)/2),width:width,height:height)
    }

    static func frameSource(_ image:CIImage, settings s:FXSettings)->CIImage {
        let crop=frameCropRect(bounds:image.extent,settings:s)
        guard crop != image.extent else {return image}
        // Crop only: never stretch or downsample the photograph.
        return image.cropped(to:crop).transformed(by:CGAffineTransform(translationX:-crop.minX,y:-crop.minY))
    }

    static func frameLayout(bounds: CGRect, settings s: FXSettings) -> (canvas:CGRect, photo:CGRect) {
        let crop=frameCropRect(bounds:bounds,settings:s)
        let framedBounds=crop == bounds ? bounds:CGRect(origin:.zero,size:crop.size)
        return naturalFrameLayout(bounds:framedBounds,settings:s)
    }

    private static func naturalFrameLayout(bounds: CGRect, settings s: FXSettings, applyAspect:Bool=true) -> (canvas:CGRect, photo:CGRect) {
        guard s.frameStyle != 0 else { return (bounds,bounds) }
        if s.frameStyle == 11 { return FXFeatureEngine.scanLayout(bounds:bounds,settings:s) }
        let minimum: Double = s.frameStyle == 7 ? 0.23 : s.frameStyle == 8 ? 0.055 : s.frameStyle == 9 ? 0.07 : s.frameStyle == 10 ? 0.15 : s.frameStyle == 4 ? 0.08 : s.frameStyle == 3 ? 0.035 : s.frameStyle == 6 ? 0.1 : 0
        let unit=min(bounds.width,bounds.height)
        // Keep subpixel rebates while solving an explicit crop; round only the
        // final canvas/placement. Old recipes and Match Image keep their pads.
        func padPixels(_ value:CGFloat)->CGFloat {s.frameAspectFill && s.frameAspect>0 ? value:value.rounded()}
        let pad = padPixels(unit*max(minimum,s.frameWidth))
        let bottom = s.frameStyle == 2 ? pad*2.8 : pad
        var w = bounds.width+pad*2, h = bounds.height+pad+bottom
        if s.frameStyle == 7 {
            // 35 mm strip: a 24 mm aperture with 5.5 mm rebate on either side.
            let vertical=verticalFrame(bounds:bounds,settings:s)
            let gauge=vertical ? bounds.width : bounds.height
            let across=max(pad,padPixels(gauge*5.5/24))
            let along=padPixels(max(unit*0.055,pad-unit*0.175))
            w=bounds.width+(vertical ? across : along)*2
            h=bounds.height+(vertical ? along : across)*2
        }
        let ratio = applyAspect ? frameAspectRatios[s.frameAspect]:0
        if ratio > 0 { if w/h < ratio { w=ceil(h*ratio) } else { h=ceil(w/ratio) } }
        let canvas = CGRect(x:0,y:0,width:ceil(w),height:ceil(h))
        let photo = CGRect(x:((w-bounds.width)/2).rounded(), y:((h-bounds.height)/2+(bottom-pad)/2).rounded(),
                           width:bounds.width,height:bounds.height)
        return (canvas,photo)
    }

    static func frameColor(_ s: FXSettings) -> CIColor {
        let rgb: [CGFloat]
        switch s.frameColor {
        case 0: rgb=[0.012,0.012,0.014]
        case 2: rgb=[0.95,0.925,0.87]
        case 3: rgb=[0.56,0.18,0.19]
        case 4: rgb=[0.43,0.49,0.37]
        case 5: rgb=[0.41,0.49,0.52]
        case 6: rgb=[s.frameRed,s.frameGreen,s.frameBlue]
        default: rgb=[1,1,1]
        }
        if s.version == 1 { return CIColor(red:rgb[0],green:rgb[1],blue:rgb[2]) }
        return CIColor(cgColor:CGColor(colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,components:rgb+[1])!)
    }

    static func linearFrameColor(_ s: FXSettings) -> CIVector {
        let color=frameColor(s)
        let cg=CGColor(colorSpace:color.colorSpace,components:[color.red,color.green,color.blue,1])!
        let converted=cg.converted(to:CGColorSpace(name:CGColorSpace.extendedLinearSRGB)!,intent:.relativeColorimetric,options:nil)!
        let rgb=converted.components!
        return CIVector(x:rgb[0],y:rgb[1],z:rgb[2])
    }

    static func verticalFrame(bounds: CGRect, settings s: FXSettings) -> Bool {
        if s.frameOrientation != 0 {return s.frameOrientation == 2}
        if s.frameAspectFill, (1...10).contains(s.frameStyle), s.frameAspect > 0 {
            return frameAspectRatios[s.frameAspect] < 1
        }
        return bounds.height > bounds.width
    }

    private func addEdgeMarkings(_ image: CIImage, photo: CGRect, settings s: FXSettings, vertical: Bool) throws -> CIImage {
        let unit=min(photo.width,photo.height)
        let margin=vertical ? photo.minX : photo.minY
        let length=Int(vertical ? photo.height : photo.width)
        let stripHeight=max(8,Int(min(margin*0.6,unit*(s.frameStyle >= 7 ? 0.034 : 0.024))))
        guard let ctx=CGContext(data:nil,width:length,height:stripHeight,bitsPerComponent:8,bytesPerRow:0,
            space:displaySpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw FXError.message("Could not render the film-edge lettering.")
        }
        // Original markings; no manufacturer logos or imitation stock names.
        let caption=s.frameCaption.replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\r",with:" ")
        let format = s.frameStyle == 7 ? "  35" : s.frameStyle == 8 ? "  120" : s.frameStyle == 9 ? "  SHEET" : s.frameStyle == 10 ? "  TRANSPARENCY" : ""
        let text="\(s.frameNumber)  ▷     \(caption)\(format)"
        let font=CTFontCreateWithName("Menlo" as CFString,CGFloat(stripHeight)*0.62,nil)
        let foreground = s.frameStyle == 10 ? CGColor(srgbRed:0.25,green:0.24,blue:0.21,alpha:0.8) : CGColor(srgbRed:0.84,green:0.69,blue:0.43,alpha:0.92)
        let attrs: [NSAttributedString.Key:Any] = [NSAttributedString.Key(kCTFontAttributeName as String):font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):foreground]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attrs))
        ctx.textPosition=CGPoint(x:CGFloat(stripHeight)*0.4,y:CGFloat(stripHeight)*0.2)
        CTLineDraw(line,ctx)
        let endLine=CTLineCreateWithAttributedString(NSAttributedString(string:"\(s.frameNumber)A  ▷",attributes:attrs))
        let textWidth=CTLineGetTypographicBounds(endLine,nil,nil,nil)
        if CGFloat(length) > CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))+CGFloat(textWidth)+20 {
            ctx.textPosition=CGPoint(x:CGFloat(length)-CGFloat(textWidth)-CGFloat(stripHeight)*0.4,y:CGFloat(stripHeight)*0.2)
            CTLineDraw(endLine,ctx)
        }
        guard let cg=ctx.makeImage() else { throw FXError.message("Could not create the film-edge lettering.") }
        let strip=CIImage(cgImage:cg)
        // Keep text between photo and perforations, regardless of canvas aspect.
        let gap=s.frameStyle == 10 ? min(margin*0.5,unit*0.18) : unit*(s.frameStyle == 7 ? 0.024 : s.frameStyle >= 8 ? 0.015 : s.frameStyle == 4 ? 0.006 : 0.008)
        var result=image
        if vertical {
            let rotated=strip.transformed(by:CGAffineTransform(rotationAngle:.pi/2))
            for x in [photo.minX-gap,photo.maxX+gap+CGFloat(stripHeight)] {
                result=rotated.transformed(by:CGAffineTransform(translationX:x,y:photo.minY)).composited(over:result)
            }
        } else {
            for y in [photo.minY-gap-CGFloat(stripHeight),photo.maxY+gap] {
                result=strip.transformed(by:CGAffineTransform(translationX:photo.minX,y:y)).composited(over:result)
            }
        }
        return result.cropped(to:image.extent)
    }

    func display(_ image: CIImage) throws -> NSImage {
        guard let cg = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: displaySpace) else {
            throw FXError.message("Could not create an image preview.")
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    // Commit only complete output; moveItem refuses to replace an existing file.
    // Metadata is copied selectively to avoid stale thumbnails, orientation or RAW develop XMP.
    func save(_ image: CIImage, input: URL?, output: URL, settings: FXSettings, original: String, originalUUID: String? = nil, artifactID: String? = nil, sourceMode: FXSourceMode? = nil) throws {
        let lease=try FXOutputLease(output:output);defer { withExtendedLifetime(lease) {} }
        let fm = FileManager.default
        let recipeURL = URL(fileURLWithPath: output.path + ".dunkelkammer.json")
        guard output.pathExtension.lowercased() == "tif" || output.pathExtension.lowercased() == "tiff" else {
            throw FXError.message("Please use a .tif or .tiff filename.")
        }
        guard !fm.fileExists(atPath: output.path), !fm.fileExists(atPath: recipeURL.path),
              !fm.fileExists(atPath: output.path + ".prismfx.json") else {
            throw FXError.message("That output or its settings file already exists. Choose a new filename.")
        }
        try FXOutputLease.clearTemporary(output:output,artifactID:artifactID)
        let temp = FXOutputLease.temporary(output:output,artifactID:artifactID)
        let recipeTemp = temp.appendingPathExtension("json")
        defer { try? fm.removeItem(at: temp); try? fm.removeItem(at: recipeTemp) }
        let settings = try subjects.prepare(settings,source:image,identity:originalUUID ?? original,engine:self)
        let result = try render(image, settings: settings, identity: originalUUID ?? original)
        var space = displaySpace
        var metadata: [CFString: Any] = [:]
        if let input, let src = CGImageSourceCreateWithURL(input as CFURL, nil) {
            if let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
               let sourceSpace = cg.colorSpace, sourceSpace.model == .rgb { space = sourceSpace }
            if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                for key in [kCGImagePropertyExifDictionary, kCGImagePropertyIPTCDictionary,
                            kCGImagePropertyGPSDictionary, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
                    metadata[key] = props[key]
                }
                if var exif = metadata[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                    exif[kCGImagePropertyExifPixelXDimension] = Int(result.extent.width)
                    exif[kCGImagePropertyExifPixelYDimension] = Int(result.extent.height)
                    metadata[kCGImagePropertyExifDictionary] = exif
                }
                if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                    var safe: [CFString: Any] = [:]
                    for key in [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFDateTime,
                                kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright] { safe[key] = tiff[key] }
                    metadata[kCGImagePropertyTIFFDictionary] = safe
                }
            }
        }
        metadata[kCGImagePropertyOrientation] = 1
        var tiff = metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        tiff[kCGImagePropertyTIFFSoftware] = "Analogue Atelier 0.17.0 Demo"
        tiff[kCGImagePropertyTIFFCompression] = 5 // Lossless LZW.
        metadata[kCGImagePropertyTIFFDictionary] = tiff
        guard let cg = context.createCGImage(result, from: result.extent, format: .RGBA16, colorSpace: space),
              let dst = CGImageDestinationCreateWithURL(temp as CFURL, UTType.tiff.identifier as CFString, 1, nil)
        else { throw FXError.message("Could not prepare the 16-bit TIFF. Check available memory and folder permissions.") }
        CGImageDestinationAddImage(dst, cg, metadata as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw FXError.message("Could not finish saving the TIFF. Check free disk space.") }
        guard let check = CGImageSourceCreateWithURL(temp as CFURL, nil),
              let saved = CGImageSourceCreateImageAtIndex(check, 0, nil),
              saved.bitsPerComponent == 16, saved.width == Int(result.extent.width),
              saved.height == Int(result.extent.height) else { throw FXError.message("The saved TIFF failed verification.") }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let sourceQuality = try input.map { try FXSourceQuality.inspect($0) }
        try enc.encode(FXRecipe(original: original, settings: settings, artifactID: artifactID, sourceMode: sourceMode, sourceQuality: sourceQuality, originalUUID: originalUUID)).write(to: recipeTemp, options: .atomic)
        try fm.moveItem(at: recipeTemp, to: recipeURL)
        do { try fm.moveItem(at: temp, to: output) }
        catch { try? fm.removeItem(at: recipeURL); throw error }
    }

    static func demo() -> CIImage {
        let w = 1500, h = 1000
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = [CGColor(red: 0.04, green: 0.065, blue: 0.13, alpha: 1),
                      CGColor(red: 0.35, green: 0.29, blue: 0.31, alpha: 1),
                      CGColor(red: 0.16, green: 0.28, blue: 0.43, alpha: 1)]
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0,0.5,1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0,y: 0), end: CGPoint(x: 0,y: h), options: [])
        ctx.setFillColor(CGColor(red: 0.03, green: 0.045, blue: 0.065, alpha: 1))
        ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: 0,y: 400)); ctx.addLine(to: CGPoint(x: 340,y: 580))
        ctx.addLine(to: CGPoint(x: 640,y: 330)); ctx.addLine(to: CGPoint(x: 1150,y: 490))
        ctx.addLine(to: CGPoint(x: 1500,y: 360)); ctx.addLine(to: CGPoint(x: 1500,y: 0)); ctx.closePath(); ctx.fillPath()
        ctx.setFillColor(CGColor(red: 1, green: 0.91, blue: 0.76, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 1122,y: 742,width: 36,height: 36))
        for i in 0..<20 {
            ctx.setFillColor(CGColor(gray: CGFloat(0.22 + Double(i)*0.037), alpha: 1))
            ctx.fill(CGRect(x: 120+i*63, y: 100, width: 40, height: 40))
        }
        return CIImage(cgImage: ctx.makeImage()!)
    }
}
