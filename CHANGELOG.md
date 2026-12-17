## 2.4.1

Fixes the Android build of apps that turn on AGP 9 built-in Kotlin
([#11](https://github.com/erykkruk/flutter_vibration_animation/issues/11)).
No Dart, Kotlin or Swift code changed, and minSdk, compileSdk and the Flutter
and Dart constraints stay the same.

### Fixed
- Android: the plugin applies the Kotlin Gradle Plugin only when built-in
  Kotlin is off (AGP 8, or AGP 9 with `android.builtInKotlin=false`). Apps on
  AGP 9 with `android.builtInKotlin=true` no longer fail with "The
  'org.jetbrains.kotlin.android' plugin is no longer required for Kotlin
  support since AGP 9.0", and Flutter no longer warns that haptic_kit
  applies KGP.
- Android: `jvmTarget` 17 is set through `kotlin { compilerOptions }` when
  the Kotlin extension provides it, and through `kotlinOptions` on older
  Kotlin Gradle Plugin versions.

## 2.4.0

Fully backward compatible: every change is additive. No existing signature,
return type or class member changed, and no existing call path throws
anything new or behaves differently.

### Added
- `HapticEnvelope`: one continuous vibration that glides between intensity
  and sharpness control points (`rampTo`), with an `initialSharpness`. On
  Android 16+ (API 36) it plays as a native `BasicEnvelopeBuilder` envelope
  effect when `Vibrator.areEnvelopeEffectsSupported()` is true, fitted to
  the limits from `Vibrator.getEnvelopeEffectInfo()`. On iOS it is a single
  continuous Core Haptics event shaped by intensity and sharpness parameter
  curves. Everywhere else it is approximated as a waveform of 20 ms steps,
  so `play()` works on every device.
- `HapticEnvelope.isNativelySupported()`: whether this device renders
  envelopes natively. A query, so it works while `HapticSettings.enabled`
  is false.
- `Haptics.impact(style, intensity: ...)`: optional `intensity` (0.0 to 1.0)
  to play an impact weaker or stronger. iOS uses
  `impactOccurred(intensity:)`; Android 11+ plays a scaled composition
  primitive when the vibrator supports it and the unscaled tap otherwise.
  Leaving it out keeps the previous behaviour and channel arguments.

### Changed
- Android `compileSdk` is now 36, needed to reference the Android 16
  envelope APIs. Every call to them is guarded by an `SDK_INT` check;
  `minSdk` stays 21 and older devices behave exactly as before.

## 2.3.2

- No analyzer warnings on Flutter 3.50, which deprecates `package:flutter/material.dart`. Files that use no Material widgets now import `package:flutter/widgets.dart`. Files that use Material widgets keep the old import with an ignore comment, because its replacement `material_ui` requires Flutter 3.47 or newer. No API or behaviour changes, and the minimum SDK stays the same.

## 2.3.1

### Fixed
- iOS only: Core Haptics patterns, waveforms and one-shots no longer go
  silent after the app has been in the background. iOS stops the shared
  `CHHapticEngine` when the app is suspended (and on audio-session
  interrupts and idle timeouts), and the handler kept reusing the stopped
  instance, so every later `start(atTime:)` failed inside the swallowed
  `do/catch`. The stop is now tracked in `stoppedHandler` and the engine is
  started again before the next play, and a restart that fails after a
  haptic server reset is retried the same way. No API change. Thanks
  @Kayke-ns.

## 2.3.0

Fully backward compatible: every change is additive or a bug fix. No
existing signature, return type or class member changed, no new required
parameter was added, and no existing call path throws anything new.

### Added
- `Haptics.semantic(SemanticHaptic)`: name the UI event (`confirm`,
  `reject`, `toggleOn`, `toggleOff`, `gestureStart`, `gestureEnd`,
  `gestureThresholdActivate`, `gestureThresholdDeactivate`, `dragStart`,
  `segmentTick`, `segmentFrequentTick`, `longPress`) and play each
  platform's native signal for it. Android uses `View.performHapticFeedback`,
  which respects the user's touch-feedback setting, with the API 30 and
  API 34 `HapticFeedbackConstants` where available and the closest older
  constant below that. iOS maps each value to the closest
  `UIFeedbackGenerator`.
- `HapticComposition` and `HapticPrimitive`: Android 11+ composition
  primitives (`click`, `tick`, `lowTick`, `quickRise`, `slowRise`,
  `quickFall`, `thud`, `spin`) with per-primitive scale and delay. Played
  natively when the vibrator supports every primitive in the composition,
  otherwise approximated as a whole with intensity and sharpness events
  (Core Haptics on iOS, a waveform on Android).
- `HapticComposition.supportedPrimitives()`: the primitives the vibrator
  renders natively (Android 11+; always empty on iOS). A new static query,
  so `HapticCapabilities` itself is unchanged.
- Example app: a "haptic fired: ..." indicator for every haptic sent to the
  platform, and an auto-playing showcase of all widgets. README GIFs are
  recorded from it.

### Fixed
- Animated widgets no longer raise an uncaught async error on every tap when
  haptics cannot play. Their haptics are decorative, so a
  `VibrationException` (no plugin on web or desktop, a native failure, an
  unmocked channel in widget tests) is now absorbed and the widget keeps
  animating and calling its callbacks. Direct `Haptics`, `Vibration` and
  `HapticPattern` calls still throw as before.
- iOS only: `Vibration.vibrateWaveform` with a negative timing no longer
  pulls every later event earlier, down to a negative start time. The iOS
  waveform now treats negative timings as 0. No new exceptions: the Dart
  call does not validate negative timings, so behavior on Android is
  exactly as in 2.2.0.
- Shortened the pubspec description to fit pub.dev's 60-180 character limit.

### Changed
- Documented every public constructor and field, including `HapticBounce`,
  `HapticPulse`, `HapticCapabilities`, `HapticEvent` and `HapticEvent.toMap`.
- Synced the podspec version with the package version and updated the
  README install snippet to `^2.3.0`.
- Example app: fixed the iOS Swift Package Manager setup. The Xcode project
  still pointed at the old `ios/haptic_kit` package and duplicated the one
  Flutter generates, so `flutter build ios` failed. It also opts in to SPM in
  its own pubspec, since it has no Podfile.
- Declared the analyzer excludes Flutter's analysis-options migration adds,
  so `flutter pub get` no longer leaves the tree dirty.

## 2.2.0

- Added `HapticSettings`, an app-wide switch for every haptic in the package.
  `HapticSettings.enabled = false` turns each `Haptics`, `Vibration`,
  `VibrationPatterns` and widget call into a no-op without a check at the
  call site. Disabled calls are skipped before the method channel, so an app
  whose user turned haptics off makes no platform calls at all.
- `Vibration.cancel()` and capability queries still reach the platform while
  disabled: stopping something already running, or reading what the device
  supports, is not playback.
- Added `HapticSettings.capabilities`, a cached read of
  `HapticCapabilities.query()`. A failed query is not cached, so a transient
  error cannot pin an "unsupported" answer for the session.
  `resetCapabilitiesCache()` clears it, `cachedCapabilities` exposes it
  synchronously, and `HapticCapabilities.query()` still bypasses the cache.
- Added `HapticSettings.isAvailable`, covering both the device's vibrator and
  the app's own preference in one check.
- Raised `flutter_lints` to `^6.0.0`.

## 2.1.3

- Maintenance release.

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.1.2] - 2026-07-10

### Changed
- Set the pubspec `documentation:` field so the pub.dev "Documentation" link
  points to the hosted docs at codigee.com/open-source/haptic-kit.

## [2.1.1] - 2026-07-10

### Added
- Hosted documentation on the Codigee open-source site — README now links to the
  [overview](https://codigee.com/open-source/haptic-kit),
  [animated widgets](https://codigee.com/open-source/haptic-kit/widgets) and
  [patterns & haptics API](https://codigee.com/open-source/haptic-kit/patterns) pages.

## [2.1.0] - 2026-07-10

### Added
- **`HapticPulse` widget** — a looping "breathing" scale pulse that fires a
  haptic impact on every beat, the attention-getting counterpart to the
  one-shot `HapticShake`. Auto-plays on mount (`autoPlay`), loops forever or
  for a fixed number of beats (`pulseCount`), and exposes `start()` / `stop()`
  / `isPulsing` via `GlobalKey<HapticPulseState>` for manual control.
  Configurable `minScale`, `maxScale`, `period`, `impactStyle` and a
  visual-only `haptics: false` mode. No new native code — composes the
  existing `Haptics.impact` primitive.

## [2.0.0] - 2026-07-09

### Added
- **Swift Package Manager support** — added `ios/haptic_kit/Package.swift` and a
  `ios/haptic_kit/Sources/haptic_kit/` directory holding the plugin's Swift
  sources (moved from `ios/Classes/`). Flutter 3.44+ projects can now resolve
  this plugin via SPM; CocoaPods continues to work unchanged.

### Changed
- **BREAKING: minimum iOS deployment target raised from 12.0 to 15.0.** Apps
  targeting iOS 12–14 must either stay on `1.x` or raise their own deployment
  target. The plugin's runtime APIs are still guarded for iOS 13.0+ (Core
  Haptics), but the SPM tooling and example require iOS 15.0.
- Moved iOS sources from `ios/Classes/` to `ios/haptic_kit/Sources/haptic_kit/`
  and updated the podspec `source_files` accordingly.

### Migration
- Ensure your iOS app's `IPHONEOS_DEPLOYMENT_TARGET` (and Podfile `platform`) is
  `15.0` or higher before upgrading to `2.0.0`.

## [1.0.1] - 2026-06-07

### Added
- `VibrationPatterns.doubleTap()` — two quick equal taps for double-tap
  acknowledgement feedback.

## [1.0.0] - 2026-05-13

### Changed
- Promoted to **stable 1.0.0**. The public API is considered stable
  going forward — breaking changes will be reflected in a MAJOR version
  bump per Semantic Versioning.

## [0.1.2] - 2026-05-13

### Changed
- **Package renamed** from `flutter_haptics` to `haptic_kit` because the
  former was rejected by pub.dev as too similar to the abandoned
  `flutter_haptic` package. The repository URL is unchanged.
- All identifiers updated to match: `HapticKitPlugin` (Android Kotlin
  + iOS Swift), `HapticKitChannel` (Dart), Android package
  `dev.erykkruk.haptic_kit`, method channel `dev.erykkruk/haptic_kit`.
- Import path is now
  `package:haptic_kit/haptic_kit.dart`.
- Version 0.1.1 was tagged in git but never published — the public
  history starts at `haptic_kit` 0.1.2.

## [0.1.1] - 2026-05-13

### Changed
- **Package renamed** from `flutter_vibration_animation` to `flutter_haptics`
  to match the actual surface (`Haptics`, `HapticPattern`, `HapticBounce`,
  …) and to surface the library to users searching for haptic feedback
  rather than vibration animations. The GitHub repository keeps its
  original URL.
- Method channel renamed from `dev.erykkruk/flutter_vibration_animation`
  to `dev.erykkruk/flutter_haptics`. Android package and plugin class
  renamed accordingly (`dev.erykkruk.flutter_haptics.FlutterHapticsPlugin`).
  iOS podspec and plugin class renamed (`FlutterHapticsPlugin`).
- `Haptics.prepare()` now returns `Future<bool>` instead of `Future<void>`
  — `true` when the platform actually pre-warmed haptic generators (iOS),
  `false` when the call is a no-op on the current platform (Android).
- `HapticBounce` now validates `pressedScale` (must be in `(0, 1)`) and
  `overshootScale` (must be `>= 1.0`) at runtime, not only in debug. Bad
  values now throw `ArgumentError` instead of silently producing
  inverted scales in release builds.
- Dropped the deprecated `library flutter_vibration_animation;` directive
  from the barrel — modern Dart no longer requires it.
- Barrel-level doc comment now lists all 8 animated widgets, making them
  discoverable via IDE autocompletion on the `flutter_haptics` import.
- Pub.dev topics updated: `haptics`, `vibration`, `haptic-feedback`,
  `animation`, `widgets`.

### Added
- Boundary-condition tests for `InvalidVibrationArgumentException`:
  negative duration, amplitude below `kMinAmplitude`, amplitude above
  `kMaxAmplitude`, amplitude at the upper boundary, empty timings,
  negative waveform amplitude, out-of-range `repeat` index.
- Tests covering the new `Haptics.prepare()` return value for both
  platform paths (iOS true / Android false).
- Test covering the `invalid_argument` platform error code mapping to
  `InvalidVibrationArgumentException`.

## [0.1.0] - 2026-04-30

### Added
- Initial release.
- `Haptics` — impact (light/medium/heavy/soft/rigid), notification
  (success/warning/error), selection, prepare.
- `Vibration` — one-shot, custom waveforms with amplitude control,
  predefined OS effects, cancel.
- `HapticPattern` — fluent builder for Core Haptics events
  (intensity + sharpness, transient + continuous).
- `VibrationPatterns` — heartbeat, notification, alarm, tick, success,
  failure, charge-up.
- `HapticCapabilities` — runtime detection of vibrator hardware,
  amplitude control, Core Haptics, predefined effects.
- Android implementation (Kotlin) with `Vibrator` / `VibratorManager`
  (API 31+), `VibrationEffect.createOneShot` / `createWaveform`
  (API 26+), `createPredefined` (API 29+) and pre-API-26 fallbacks.
- iOS implementation (Swift) with `UIImpactFeedbackGenerator`,
  `UINotificationFeedbackGenerator`, `UISelectionFeedbackGenerator` and
  `CHHapticEngine` for custom patterns. AudioServices fallback for
  devices without Core Haptics.
- `HapticToggle` — animated switch with custom-painted thumb, spring-back
  `easeOutBack` curve and a selection tick on every flip.
- `HapticSlider` — wraps the standard `Slider` and fires a light tick at
  every detent crossing (configurable via `divisions` or `tickEvery`),
  with a heavier tick at the min/max endpoints.
- `HapticStepper` — composes two `HapticBounce` buttons around a sliding
  number; light haptic on each step, heavy haptic when hitting `min`/`max`.
- `HapticShake` — externally-triggered horizontal wiggle animation
  (6-segment decaying `TweenSequence`) with an error notification haptic.
  Triggered via `GlobalKey<HapticShakeState>().shake()`.
- `SlideToConfirm` — drag-to-confirm pill (Uber-style) with light ticks at
  25/50/75% drag, heavy thump on completion, and spring-back with a tick
  on early release. State exposes `reset()` for re-arming.
- `HapticRating` — star row that cascade-fills with one selection tick per
  star when tapped, configurable cascade delay.
- README "Building your own widget" section with the recurring pattern
  (one controller, gated thresholds, atomic cancel) and a table mapping
  each interaction moment to the right haptic.
- `HapticBounce` widget — drop-in tap wrapper with squash + recoil +
  elastic-settle bounce (3-segment `TweenSequence` with weights 1:2:3)
  synchronised with light/medium haptic impacts.
- `PressAndHoldToConfirm` widget — long-press confirmation with a
  finger-tracking progress ring, 12-tick densifying haptic schedule,
  escalating intensity (selection → light → medium → heavy) and a final
  heavy impact on completion. Single `AnimationController` drives the
  ring, haptics and callback in lock-step. Single-pointer guard,
  cancel-on-early-release, and `reset()` for re-arming.
- Showcase example app with five animated demos:
  - Typewriter — auto-typing text with a `selection` tick per character.
  - Heartbeat — pulsing heart icon synced with `VibrationPatterns.heartbeat`.
  - Loading ramp — progress bar 0→100% with light → medium → heavy haptic
    impacts at 25/50/75% and a `success` notification at 100%.
  - Bouncy press — gradient circle wrapped in `HapticBounce`.
  - Press & hold to unbox — gift-box card wrapped in
    `PressAndHoldToConfirm` that opens to a celebration on completion.
