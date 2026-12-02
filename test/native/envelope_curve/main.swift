// Compile together with EnvelopeCurveLayout.swift and run the binary:
//
//   swiftc darwin/haptic_kit/Sources/haptic_kit/EnvelopeCurveLayout.swift \
//     test/native/envelope_curve/main.swift -o /tmp/envelope_curve_test
//   /tmp/envelope_curve_test

import Foundation

var failures = 0

func check(_ condition: Bool, _ description: String) {
    if !condition {
        failures += 1
        print("FAIL: \(description)")
    }
}

func test(_ name: String, _ body: () -> Void) {
    let before = failures
    body()
    print("\(failures == before ? "ok  " : "FAIL") \(name)")
}

func point(_ intensity: Double, _ sharpness: Double, _ durationMs: Int) -> [String: Any] {
    return [
        "intensity": NSNumber(value: intensity),
        "sharpness": NSNumber(value: sharpness),
        "durationMs": NSNumber(value: durationMs),
    ]
}

typealias Point = EnvelopeCurveLayout.Point

test("starts at zero intensity and the initial sharpness") {
    let layout = EnvelopeCurveLayout(
        initialSharpness: 0.3,
        controlPoints: [point(1, 0.9, 200), point(0, 0.1, 100)]
    )!
    check(layout.intensity.count == 1, "expected one intensity curve")
    check(layout.intensity[0].points == [
        Point(time: 0, value: 0), Point(time: 0.2, value: 1), Point(time: 0.3, value: 0),
    ], "intensity points: \(layout.intensity[0].points)")
    check(layout.sharpness[0].points == [
        Point(time: 0, value: 0.3), Point(time: 0.2, value: 0.9), Point(time: 0.3, value: 0.1),
    ], "sharpness points: \(layout.sharpness[0].points)")
    check(abs(layout.duration - 0.3) < 1e-9, "duration should be 0.3 s, got \(layout.duration)")
}

test("clamps values into 0...1") {
    let layout = EnvelopeCurveLayout(
        initialSharpness: 2,
        controlPoints: [point(1.5, -1, 100), point(0, 0, 100)]
    )!
    check(layout.sharpness[0].points[0].value == 1, "initial sharpness should clamp to 1")
    check(layout.intensity[0].points[1].value == 1, "intensity should clamp to 1")
    check(layout.sharpness[0].points[1].value == 0, "sharpness should clamp to 0")
}

test("skips points without a positive duration") {
    let layout = EnvelopeCurveLayout(
        initialSharpness: 0,
        controlPoints: [point(1, 1, 0), point(0, 0, 100)]
    )!
    check(layout.intensity[0].points.count == 2, "zero-duration point should be skipped")
}

test("returns nil when nothing can play") {
    check(EnvelopeCurveLayout(initialSharpness: 0, controlPoints: []) == nil, "empty envelope")
    check(
        EnvelopeCurveLayout(initialSharpness: 0, controlPoints: [point(0, 0, 0)]) == nil,
        "envelope without duration"
    )
}

test("splits long envelopes into curves of at most 16 points sharing boundaries") {
    let points = (0..<20).map { i in point(i == 19 ? 0 : 0.5, 0.5, 10) }
    let layout = EnvelopeCurveLayout(initialSharpness: 0, controlPoints: points)!
    // 21 points: the start plus 20 control points.
    check(layout.intensity.count == 2, "expected two curves, got \(layout.intensity.count)")
    check(
        layout.intensity.allSatisfy { $0.points.count <= EnvelopeCurveLayout.maxPointsPerCurve },
        "no curve may exceed the Core Haptics limit"
    )
    let first = layout.intensity[0]
    let second = layout.intensity[1]
    check(first.points.count == 16, "first curve should be full")
    check(second.points.count == 6, "second curve should hold the rest plus the shared point")
    check(abs(second.relativeTime - 0.15) < 1e-9, "second curve starts at the 16th point")
    check(second.points[0].time == 0, "curve points are relative to the curve start")
    check(second.points[0].value == first.points[15].value, "boundary point is shared")
    let total = layout.intensity.map { $0.points.count }.reduce(0, +) - (layout.intensity.count - 1)
    check(total == 21, "every point appears once apart from shared boundaries, got \(total)")
}

test("exactly 16 points fit in one curve") {
    let points = (0..<15).map { i in point(i == 14 ? 0 : 1, 0, 10) }
    let layout = EnvelopeCurveLayout(initialSharpness: 0, controlPoints: points)!
    check(layout.intensity.count == 1, "16 points should fit in a single curve")
}

if failures > 0 {
    print("\(failures) check(s) failed")
    exit(1)
}
print("all envelope curve tests passed")
