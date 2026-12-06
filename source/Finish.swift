import CoreImage
import SwiftUI

enum FXEffect: String, Codable, CaseIterable {
    case tone, richness, skin, negativePrint, splitToning
    case lens, aberration, motion, prism, bloom, halation, flares, leak, wear, grain, vignette

    var title: String {
        switch self {
        case .tone: return "Film Color"
        case .richness: return "Richness"
        case .skin: return "Skin Bias"
        case .negativePrint: return "Negative & Print"
        case .splitToning: return "Split Toning"
        case .lens: return "Lens Character"
        case .aberration: return "Chromatic Aberration"
        case .motion: return "Slow Shutter"
        case .prism: return "Prism & Refraction"
        case .bloom: return "Bloom"
        case .halation: return "Halation"
        case .flares: return "Lens Flares"
        case .leak: return "Light Leak"
        case .wear: return "Dust & Scratches"
        case .grain: return "Grain"
        case .vignette: return "Vignette"
        }
    }
}

extension FXSettings {
    var hasEnabledFinish: Bool { finishAmount > 0 && bypassedEffects.count < FXEffect.allCases.count }

    // Only the render copy is neutralized. Recipes retain every slider, seed,
    // layer, source link and mask, so switching back on restores the exact look.
    var applyingBypasses: FXSettings {
        var s = self
        for effect in bypassedEffects {
            switch effect {
            case .tone:
                s.exposure=0; s.contrast=1; s.blackLift=0; s.rolloff=0
                s.saturation=1; s.temperature=0; s.tint=0; s.bleach=0
            case .richness: s.density=0
            case .skin: s.skinBias=0
            case .negativePrint:
                s.negativeLook=0; s.paperLook=0
                s.printerCyan=0; s.printerMagenta=0; s.printerYellow=0
            case .splitToning: s.shadowAmount=0; s.highlightAmount=0
            case .lens: s.optics.mode=0
            case .aberration: s.optics.aberration=0
            case .motion: s.motion.mode=0
            case .prism: s.prism.mode=0
            case .bloom: s.bloom=0
            case .halation: s.halation=0
            case .flares:
                s.primaryFlareEnabled=false; s.linkedLight.enabled=false; s.flareLayers=[]
            case .leak: s.leakAmount=0
            case .wear: s.wear.amount=0
            case .grain: s.grain=0
            case .vignette: s.vignette=0
            }
        }
        return s
    }
}

extension EditorModel {
    func effectEnabled(_ effect: FXEffect) -> Binding<Bool> {
        Binding(get: { !self.settings.bypassedEffects.contains(effect) }, set: { enabled in
            var s=self.settings; s.version=12
            if enabled { s.bypassedEffects.remove(effect) }
            else { s.bypassedEffects.insert(effect) }
            self.settings=s
            self.undoManager?.setActionName("\(enabled ? "Enable" : "Bypass") \(effect.title)")
        })
    }
}

struct FXInspectorGroup<Content: View>: View {
    @EnvironmentObject private var model: EditorModel
    let title: String
    let effect: FXEffect?
    let onCollapse: (() -> Void)?
    let content: Content

    init(_ title: String, onCollapse: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.effect = nil
        self.onCollapse = onCollapse
        self.content = content()
    }

    init(effect: FXEffect, onCollapse: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = effect.title
        self.effect = effect
        self.onCollapse = onCollapse
        self.content = content()
    }

    private var isExpanded: Binding<Bool> {
        Binding(get: { model.expandedGroups.contains(title) }, set: { expanded in
            if expanded {
                model.expandedGroups.insert(title)
            } else {
                model.expandedGroups.remove(title)
                onCollapse?()
            }
        })
    }

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: isExpanded) {
                if let effect {
                    Toggle("Enable \(title)", isOn: model.effectEnabled(effect))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help("Bypass this effect while keeping its settings.")
                }
                content
            } label: {
                HStack {
                    Text(title).fontWeight(.medium)
                    if let effect, model.settings.bypassedEffects.contains(effect) {
                        Spacer()
                        Text("Bypassed").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct FXFinishControls: View {
    @EnvironmentObject var model: EditorModel

    var body: some View {
        FXSlider(name: "Finish Amount", value: model.featureValue(\.finishAmount), range: 0...1)
            .help("Blend all enabled effects with your starting photo. The frame stays unchanged.")
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
    }
}
