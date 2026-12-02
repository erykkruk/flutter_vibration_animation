import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haptic_kit/haptic_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.erykkruk/haptic_kit');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final calls = <MethodCall>[];
  Object? capabilitiesReply;

  setUp(() {
    calls.clear();
    capabilitiesReply = null;
    HapticSettings.enabled = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'capabilities.query') return capabilitiesReply;
      return null;
    });
  });

  tearDown(() {
    HapticSettings.enabled = true;
    messenger.setMockMethodCallHandler(channel, null);
  });

  Map<Object?, Object?> args() =>
      calls.single.arguments as Map<Object?, Object?>;

  List<Map<Object?, Object?>> argList(String key) =>
      (args()[key]! as List<Object?>).cast<Map<Object?, Object?>>();

  HapticEnvelope swell() => HapticEnvelope.builder(initialSharpness: 0.2)
      .rampTo(
        intensity: 1.0,
        sharpness: 0.8,
        duration: const Duration(milliseconds: 100),
      )
      .rampTo(
        intensity: 0.0,
        sharpness: 0.4,
        duration: const Duration(milliseconds: 40),
      );

  group('Haptics.impact intensity', () {
    test('sends the intensity next to the style', () async {
      await Haptics.impact(HapticImpactStyle.medium, intensity: 0.4);

      expect(calls.single.method, 'haptic.impact');
      expect(calls.single.arguments, {'style': 'medium', 'intensity': 0.4});
    });

    test('leaves the arguments unchanged when intensity is omitted', () async {
      await Haptics.impact(HapticImpactStyle.rigid);

      expect(calls.single.arguments, {'style': 'rigid'});
    });

    test('accepts both ends of the range', () async {
      await Haptics.impact(HapticImpactStyle.light, intensity: 0.0);
      await Haptics.impact(HapticImpactStyle.heavy, intensity: 1.0);

      expect(calls, hasLength(2));
    });

    test('rejects intensity outside [0, 1] without a platform call', () {
      for (final bad in [-0.1, 1.1, double.nan]) {
        expect(
          () => Haptics.impact(HapticImpactStyle.medium, intensity: bad),
          throwsA(isA<InvalidVibrationArgumentException>()),
        );
      }
      expect(calls, isEmpty);
    });

    test('is a no-op while HapticSettings is disabled', () async {
      HapticSettings.enabled = false;

      await Haptics.impact(HapticImpactStyle.medium, intensity: 0.5);

      expect(calls, isEmpty);
    });
  });

  group('HapticEnvelope', () {
    test('sends initial sharpness and control points', () async {
      await swell().play();

      expect(calls.single.method, 'envelope.play');
      expect(args()['initialSharpness'], 0.2);
      expect(argList('controlPoints'), [
        {'intensity': 1.0, 'sharpness': 0.8, 'durationMs': 100},
        {'intensity': 0.0, 'sharpness': 0.4, 'durationMs': 40},
      ]);
    });

    test('reports length and total duration', () {
      final envelope = swell();

      expect(envelope.length, 2);
      expect(envelope.duration, const Duration(milliseconds: 140));
    });

    test('approximates each ramp with 20 ms steps sampled at their middle',
        () async {
      await swell().play();

      final events = argList('fallbackEvents');
      // 100 ms rise = 5 steps, 40 ms fall = 2 steps.
      expect(events, hasLength(7));
      expect(
        events.map((e) => e['relativeTimeMs']),
        [0, 20, 40, 60, 80, 100, 120],
      );
      expect(events.every((e) => e['durationMs'] == 20), isTrue);
      expect(events.first['intensity'], closeTo(0.1, 1e-9));
      expect(events.first['sharpness'], closeTo(0.26, 1e-9));
      expect(events[4]['intensity'], closeTo(0.9, 1e-9));
      // The fall starts from the rise's peak.
      expect(events[5]['intensity'], closeTo(0.75, 1e-9));
      expect(events[6]['intensity'], closeTo(0.25, 1e-9));
    });

    test('shortens the last step of a ramp to what is left of it', () async {
      await HapticEnvelope.builder()
          .rampTo(
            intensity: 0.0,
            sharpness: 0.0,
            duration: const Duration(milliseconds: 25),
          )
          .play();

      // Silent all the way, so there is nothing to approximate.
      expect(argList('fallbackEvents'), isEmpty);

      calls.clear();
      await HapticEnvelope.builder()
          .rampTo(
            intensity: 1.0,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 25),
          )
          .rampTo(
            intensity: 0.0,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 20),
          )
          .play();

      final events = argList('fallbackEvents');
      expect(events.map((e) => e['durationMs']), [20, 5, 20]);
      expect(events[1]['relativeTimeMs'], 20);
      expect(events[2]['relativeTimeMs'], 25);
    });

    test('leaves silent steps out so they become gaps', () async {
      await HapticEnvelope.builder()
          .rampTo(
            intensity: 0.8,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 20),
          )
          .rampTo(
            intensity: 0.0,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 20),
          )
          .rampTo(
            intensity: 0.0,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 60),
          )
          .play();

      final events = argList('fallbackEvents');
      expect(events.map((e) => e['relativeTimeMs']), [0, 20]);
    });

    test('rejects an envelope that does not end at zero intensity', () {
      final envelope = HapticEnvelope.builder().rampTo(
        intensity: 0.5,
        sharpness: 0.5,
        duration: const Duration(milliseconds: 100),
      );

      expect(
        envelope.play,
        throwsA(isA<InvalidVibrationArgumentException>()),
      );
      expect(calls, isEmpty);
    });

    test('rejects an empty envelope without a platform call', () {
      expect(
        HapticEnvelope.builder().play,
        throwsA(isA<InvalidVibrationArgumentException>()),
      );
      expect(calls, isEmpty);
    });

    test('rejects values outside [0, 1]', () {
      for (final bad in [-0.1, 1.1, double.nan]) {
        expect(
          () => HapticEnvelope.builder().rampTo(
            intensity: bad,
            sharpness: 0.5,
            duration: const Duration(milliseconds: 20),
          ),
          throwsA(isA<InvalidVibrationArgumentException>()),
        );
        expect(
          () => HapticEnvelope.builder().rampTo(
            intensity: 0.5,
            sharpness: bad,
            duration: const Duration(milliseconds: 20),
          ),
          throwsA(isA<InvalidVibrationArgumentException>()),
        );
        expect(
          () => HapticEnvelope.builder(initialSharpness: bad),
          throwsA(isA<InvalidVibrationArgumentException>()),
        );
      }
    });

    test('rejects a control point shorter than 1 ms', () {
      for (final bad in [
        Duration.zero,
        const Duration(microseconds: 900),
        const Duration(milliseconds: -5),
      ]) {
        expect(
          () => HapticEnvelope.builder().rampTo(
            intensity: 0.5,
            sharpness: 0.5,
            duration: bad,
          ),
          throwsA(isA<InvalidVibrationArgumentException>()),
        );
      }
    });

    test('is a no-op while HapticSettings is disabled', () async {
      HapticSettings.enabled = false;

      await swell().play();

      expect(calls, isEmpty);
    });

    test('maps a native error to a typed exception', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'invalid_argument', message: 'bad');
      });

      await expectLater(
        swell().play(),
        throwsA(isA<InvalidVibrationArgumentException>()),
      );
    });
  });

  group('HapticEnvelope.isNativelySupported', () {
    test('reads supportsEnvelopeEffects from the capabilities', () async {
      capabilitiesReply = {'supportsEnvelopeEffects': true};

      expect(await HapticEnvelope.isNativelySupported(), isTrue);
      expect(calls.single.method, 'capabilities.query');
    });

    test('is false when the platform omits it', () async {
      capabilitiesReply = {'hasVibrator': true};

      expect(await HapticEnvelope.isNativelySupported(), isFalse);
    });

    test('is false when the platform returns nothing', () async {
      expect(await HapticEnvelope.isNativelySupported(), isFalse);
    });

    test('still queries while HapticSettings is disabled', () async {
      HapticSettings.enabled = false;
      capabilitiesReply = {'supportsEnvelopeEffects': true};

      expect(await HapticEnvelope.isNativelySupported(), isTrue);
    });
  });
}
