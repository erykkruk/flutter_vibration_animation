import 'exceptions.dart';
import 'haptic_pattern.dart';
import 'method_channel.dart';

/// Fluent builder for a haptic envelope: one continuous vibration whose
/// intensity and sharpness glide smoothly between control points.
///
/// Where [HapticPattern] plays separate events, an envelope is a single
/// vibration that changes shape while it plays: a swell, a fade-out, a
/// charge-up that gets sharper as it grows. Every control point sets a
/// target and the time to reach it from the previous point; the envelope
/// always starts at zero intensity and must end at zero intensity.
///
/// ```dart
/// await HapticEnvelope.builder()
///     .rampTo(
///       intensity: 1.0,
///       sharpness: 0.8,
///       duration: const Duration(milliseconds: 400),
///     )
///     .rampTo(
///       intensity: 0.0,
///       sharpness: 0.2,
///       duration: const Duration(milliseconds: 150),
///     )
///     .play();
/// ```
///
/// Rendering per platform:
///
/// * Android 16+ (API 36) with envelope support - a native
///   `VibrationEffect.BasicEnvelopeBuilder` effect, which the system adapts
///   to the device's actuator.
/// * iOS with Core Haptics - one continuous `CHHapticEvent` shaped by
///   intensity and sharpness parameter curves.
/// * Everywhere else - approximated as a waveform of short steps of
///   interpolated strength, so [play] never fails because of the device.
///
/// Use [isNativelySupported] to find out which of these applies.
class HapticEnvelope {
  HapticEnvelope._(this._initialSharpness);

  /// Start building a new envelope.
  ///
  /// [initialSharpness] (`0.0` to `1.0`) is the sharpness the vibration
  /// starts at while it ramps towards the first control point.
  ///
  /// Throws [InvalidVibrationArgumentException] when [initialSharpness] is
  /// outside `[0, 1]`.
  factory HapticEnvelope.builder({double initialSharpness = 0.0}) {
    _checkUnit(initialSharpness, 'initialSharpness');
    return HapticEnvelope._(initialSharpness);
  }

  final double _initialSharpness;
  final List<_ControlPoint> _points = [];

  /// Append a control point: reach [intensity] and [sharpness] (both `0.0`
  /// to `1.0`) over [duration], gliding smoothly from the previous point.
  ///
  /// Android only guarantees steps down to 20 ms, so shorter durations may
  /// be stretched to the device's minimum there. Android recommends at most
  /// 16 control points for consistent results across devices.
  ///
  /// Throws [InvalidVibrationArgumentException] when [intensity] or
  /// [sharpness] is outside `[0, 1]` or [duration] is shorter than 1 ms.
  HapticEnvelope rampTo({
    required double intensity,
    required double sharpness,
    required Duration duration,
  }) {
    _checkUnit(intensity, 'intensity');
    _checkUnit(sharpness, 'sharpness');
    if (duration.inMilliseconds < 1) {
      throw const InvalidVibrationArgumentException(
        'envelope control point duration must be >= 1 ms',
      );
    }
    _points.add(_ControlPoint(intensity, sharpness, duration));
    return this;
  }

  /// Number of control points added so far.
  int get length => _points.length;

  /// Total time the envelope plays for.
  Duration get duration =>
      _points.fold(Duration.zero, (total, point) => total + point.duration);

  /// Whether this device renders envelopes natively rather than as an
  /// approximated waveform.
  ///
  /// * Android - true on Android 16+ (API 36) when
  ///   `Vibrator.areEnvelopeEffectsSupported()` reports support.
  /// * iOS - true on devices with Core Haptics (iPhone 8 and later).
  ///
  /// [play] works either way. Like `HapticCapabilities.query()`, this is a
  /// query, so it still reaches the platform while `HapticSettings.enabled`
  /// is false.
  static Future<bool> isNativelySupported() async {
    final raw = await HapticKitChannel.invoke<Map<Object?, Object?>>(
      'capabilities.query',
      null,
      false,
    );
    return raw?['supportsEnvelopeEffects'] == true;
  }

  /// Send the envelope to the native side and play it.
  ///
  /// Throws [InvalidVibrationArgumentException] when no control point was
  /// added, or when the last control point does not end at zero intensity
  /// (an envelope has to fade out, both platforms require it).
  Future<void> play() {
    if (_points.isEmpty) {
      throw const InvalidVibrationArgumentException(
        'envelope has no control points - add at least one with rampTo',
      );
    }
    if (_points.last.intensity != 0.0) {
      throw const InvalidVibrationArgumentException(
        'envelope must end at zero intensity - finish with rampTo(intensity: 0)',
      );
    }
    return HapticKitChannel.invoke<void>('envelope.play', {
      'initialSharpness': _initialSharpness,
      'controlPoints': [
        for (final point in _points)
          {
            'intensity': point.intensity,
            'sharpness': point.sharpness,
            'durationMs': point.duration.inMilliseconds,
          },
      ],
      'fallbackEvents': [
        for (final event in _fallbackEvents()) event.toMap(),
      ],
    });
  }

  /// Approximates the envelope with short continuous [HapticEvent]s, each
  /// holding the interpolated strength at its midpoint. Silent steps are
  /// left out, so they become gaps rather than a faint buzz.
  List<HapticEvent> _fallbackEvents() {
    final events = <HapticEvent>[];
    var fromIntensity = 0.0;
    var fromSharpness = _initialSharpness;
    var start = Duration.zero;
    for (final point in _points) {
      final totalMs = point.duration.inMilliseconds;
      final steps = (totalMs / _kFallbackStepMs).ceil();
      for (var i = 0; i < steps; i++) {
        final stepStartMs = i * _kFallbackStepMs;
        final remainingMs = totalMs - stepStartMs;
        final stepMs =
            remainingMs < _kFallbackStepMs ? remainingMs : _kFallbackStepMs;
        final t = (stepStartMs + stepMs / 2) / totalMs;
        final intensity = _lerp(fromIntensity, point.intensity, t);
        if (intensity >= _kAudibleIntensity) {
          events.add(
            HapticEvent(
              intensity: intensity,
              sharpness: _lerp(fromSharpness, point.sharpness, t),
              duration: Duration(milliseconds: stepMs),
              relativeTime: start + Duration(milliseconds: stepStartMs),
            ),
          );
        }
      }
      start += point.duration;
      fromIntensity = point.intensity;
      fromSharpness = point.sharpness;
    }
    return events;
  }

  static void _checkUnit(double value, String name) {
    if (value.isNaN || value < 0.0 || value > 1.0) {
      throw InvalidVibrationArgumentException('$name must be in [0, 1]');
    }
  }

  static double _lerp(double from, double to, double t) =>
      from + (to - from) * t;
}

class _ControlPoint {
  const _ControlPoint(this.intensity, this.sharpness, this.duration);

  final double intensity;
  final double sharpness;
  final Duration duration;
}

// Step length of the approximated waveform. 20 ms is the shortest step
// Android guarantees for native envelopes, and short enough to feel smooth.
const int _kFallbackStepMs = 20;

// Android maps intensity to an amplitude of 1..255, so anything below one
// amplitude step would still buzz faintly instead of being silent.
const double _kAudibleIntensity = 1 / 255;
