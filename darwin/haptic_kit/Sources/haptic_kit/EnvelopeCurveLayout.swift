import Foundation

/// Lays a Dart `HapticEnvelope` out as parameter curves for Core Haptics: one
/// list of (time, value) points for intensity and one for sharpness, split into
/// curves of at most `maxPointsPerCurve` points, the limit Core Haptics puts on
/// a single `CHHapticParameterCurve`.
///
/// Kept free of CoreHaptics so the layout can be tested without haptic hardware.
internal struct EnvelopeCurveLayout {

    struct Point: Equatable {
        let time: Double
        let value: Double
    }

    /// One curve: its start on the pattern timeline and its points, with times
    /// relative to that start.
    struct Curve: Equatable {
        let relativeTime: Double
        let points: [Point]
    }

    static let maxPointsPerCurve = 16

    let intensity: [Curve]
    let sharpness: [Curve]
    let duration: Double

    /// `controlPoints` hold `intensity`, `sharpness` (0...1) and `durationMs`.
    /// Returns nil when there is nothing to play.
    init?(initialSharpness: Double, controlPoints: [[String: Any]]) {
        var intensityPoints = [Point(time: 0, value: 0)]
        var sharpnessPoints = [Point(time: 0, value: EnvelopeCurveLayout.unit(initialSharpness))]
        // Summed in milliseconds and converted per point, so rounding errors
        // do not pile up along a long envelope.
        var cursorMs = 0.0
        for raw in controlPoints {
            let durationMs = (raw["durationMs"] as? NSNumber)?.doubleValue ?? 0
            guard durationMs > 0 else { continue }
            cursorMs += durationMs
            let time = cursorMs / 1000.0
            let intensity = (raw["intensity"] as? NSNumber)?.doubleValue ?? 0
            let sharpness = (raw["sharpness"] as? NSNumber)?.doubleValue ?? 0
            intensityPoints.append(Point(time: time, value: EnvelopeCurveLayout.unit(intensity)))
            sharpnessPoints.append(Point(time: time, value: EnvelopeCurveLayout.unit(sharpness)))
        }
        guard cursorMs > 0 else { return nil }
        self.intensity = EnvelopeCurveLayout.split(intensityPoints)
        self.sharpness = EnvelopeCurveLayout.split(sharpnessPoints)
        self.duration = cursorMs / 1000.0
    }

    /// Consecutive curves share their boundary point, so the value never jumps
    /// where one curve hands over to the next.
    static func split(_ points: [Point]) -> [Curve] {
        var curves: [Curve] = []
        var start = 0
        repeat {
            let end = min(start + maxPointsPerCurve, points.count)
            let origin = points[start].time
            curves.append(Curve(
                relativeTime: origin,
                points: points[start..<end].map { Point(time: $0.time - origin, value: $0.value) }
            ))
            start = end - 1
        } while start < points.count - 1
        return curves
    }

    private static func unit(_ value: Double) -> Double {
        return min(max(value, 0), 1)
    }
}
