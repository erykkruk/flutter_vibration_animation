import AudioToolbox
import UIKit

/// Bridges `UIImpactFeedbackGenerator`, `UINotificationFeedbackGenerator` and
/// `UISelectionFeedbackGenerator` to method-channel string identifiers, with
/// AudioServices fallbacks for very old devices.
internal final class HapticFeedbackHandler {

    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private lazy var lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private lazy var mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private lazy var heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)

    @available(iOS 13.0, *)
    private lazy var softGenerator = UIImpactFeedbackGenerator(style: .soft)

    @available(iOS 13.0, *)
    private lazy var rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)

    /// `intensity` (0...1) is only passed when the Dart caller asked for a
    /// scaled tap; without it the generator plays its default strength.
    func impact(style: String, intensity: Double? = nil) {
        let generator: UIImpactFeedbackGenerator
        switch style {
        case "light":
            generator = lightGenerator
        case "medium":
            generator = mediumGenerator
        case "heavy":
            generator = heavyGenerator
        case "soft":
            if #available(iOS 13.0, *) {
                generator = softGenerator
            } else {
                generator = lightGenerator
            }
        case "rigid":
            if #available(iOS 13.0, *) {
                generator = rigidGenerator
            } else {
                generator = heavyGenerator
            }
        default:
            return
        }
        generator.prepare()
        if let intensity = intensity, #available(iOS 13.0, *) {
            generator.impactOccurred(intensity: CGFloat(min(max(intensity, 0), 1)))
        } else {
            generator.impactOccurred()
        }
    }

    func notification(style: String) {
        notificationGenerator.prepare()
        switch style {
        case "success":
            notificationGenerator.notificationOccurred(.success)
        case "warning":
            notificationGenerator.notificationOccurred(.warning)
        case "error":
            notificationGenerator.notificationOccurred(.error)
        default:
            break
        }
    }

    func selection() {
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }

    /// Maps a Dart `SemanticHaptic` name to the closest UIKit generator.
    /// Keep in sync with the per-value docs in `semantic_haptic.dart`.
    func semantic(type: String) throws {
        switch type {
        case "confirm":
            notification(style: "success")
        case "reject":
            notification(style: "error")
        case "toggleOn", "dragStart":
            impact(style: "medium")
        case "toggleOff", "gestureStart":
            impact(style: "light")
        case "gestureEnd", "gestureThresholdDeactivate":
            impact(style: "soft")
        case "gestureThresholdActivate":
            impact(style: "rigid")
        case "segmentTick", "segmentFrequentTick":
            selection()
        case "longPress":
            impact(style: "heavy")
        default:
            throw PluginError.invalidArgument("Unknown semantic haptic: \(type)")
        }
    }

    func prepare() {
        selectionGenerator.prepare()
        notificationGenerator.prepare()
        lightGenerator.prepare()
        mediumGenerator.prepare()
        heavyGenerator.prepare()
        if #available(iOS 13.0, *) {
            softGenerator.prepare()
            rigidGenerator.prepare()
        }
    }

    /// Pre-API-Core-Haptics fallback for predefined effects and one-shots.
    func predefined(effect: String) {
        switch effect {
        case "tick":
            selection()
        case "click":
            impact(style: "medium")
        case "doubleClick":
            impact(style: "medium")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.impact(style: "medium")
            }
        case "heavyClick":
            impact(style: "heavy")
        default:
            break
        }
    }

    /// System vibration (~400 ms). Used as a last-resort fallback for
    /// `Vibration.vibrate(...)` when Core Haptics is unavailable.
    func systemVibrate() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}
