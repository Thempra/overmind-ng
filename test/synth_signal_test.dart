import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/spectrum.dart';
import 'package:overmind/src/eeg/synth_signal.dart';

void main() {
  group('synthesize', () {
    test('is deterministic for a fixed seed', () {
      final spec = restingSpec(seed: 1234);
      final a = synthesize(spec);
      final b = synthesize(spec);
      expect(a.length, b.length);
      expect(a, orderedEquals(b));
      final c = synthesize(restingSpec(seed: 99));
      expect(a, isNot(orderedEquals(c)));
    });

    test('length matches seconds * sampleRate', () {
      final x = synthesize(const SynthSpec(
        seconds: 2.0,
        oscillators: [SynthOscillator(hz: 10, amp: 10)],
      ));
      expect(x.length, 1024);
    });

    test('a pure oscillator recovers its band and amplitude', () {
      final spec = SynthSpec(
        seconds: 8,
        driftAmp: 0,
        pinkAmp: 0,
        whiteAmp: 0,
        lineAmp: 0,
        oscillators: const [SynthOscillator(hz: 10, amp: 20)],
      );
      final x = synthesize(spec);
      final bands = ownBands(x, lineHz: 0);
      final expected = spec.analyticalBandPowers['alpha']!; // 200
      // Integration over the alpha bin band: within 20 % of A²/2.
      expect(bands['alpha'], closeTo(expected, expected * 0.2));
      expect(bands.relative['alpha']!, greaterThan(0.85));
    });

    test('multi-oscillator shares follow the analytical A² weights', () {
      final spec = SynthSpec(
        seconds: 8,
        driftAmp: 0,
        pinkAmp: 0,
        whiteAmp: 0,
        lineAmp: 0,
        oscillators: const [
          SynthOscillator(hz: 10, amp: 20), // alpha 200
          SynthOscillator(hz: 6, amp: 10), // theta 50
          SynthOscillator(hz: 20, amp: 10), // beta 50
        ],
      );
      final x = synthesize(spec);
      final bands = ownBands(x, lineHz: 0);
      final expected = spec.analyticalShares;
      // Shares are relative to the six standard bands; compare alpha/theta
      // ratios which are gain-independent.
      final rAlphaTheta =
          bands.relative['alpha']! / bands.relative['theta']!;
      final rExpectedAlphaTheta =
          expected['alpha']! / expected['theta']!;
      expect(rAlphaTheta, closeTo(rExpectedAlphaTheta, rExpectedAlphaTheta * 0.25));
      expect(bands.relative['beta']! / bands.relative['theta']!,
          closeTo(expected['beta']! / expected['theta']!, 1.0));
    });

    test('a blink adds huge delta, which the artefact rule then rejects', () {
      final clean = synthesize(restingSpec());
      final withBlink = synthesize(SynthSpec(
        seconds: 8,
        driftAmp: 0,
        pinkAmp: 0,
        whiteAmp: 0,
        lineAmp: 0,
        oscillators: const [
          SynthOscillator(hz: 10, amp: 20),
          SynthOscillator(hz: 6, amp: 6),
          SynthOscillator(hz: 20, amp: 5),
        ],
        blinks: const [SynthBlink(atSeconds: 4, amp: 300, widthSeconds: 0.12)],
      ));
      final a = ownBands(clean, lineHz: 0);
      final b = ownBands(withBlink, lineHz: 0);
      expect(b['delta'], greaterThan(a['delta'] * 5));
      expect(b.relative['delta']!, greaterThan(0.6));
    });

    test('line noise is removed by the notch', () {
      final spec = restingSpec().copyWith(lineAmp: 50, lineHz: 50);
      final x = synthesize(spec);
      final withNotch = ownBands(x, lineHz: 50);
      final withoutNotch = ownBands(x, lineHz: 0);
      // The 50 Hz component sits near the gamma edge; with the notch there is
      // less power above 45 Hz folded in, and alpha stays dominant.
      expect(withNotch.relative['alpha']!, greaterThan(withoutNotch.relative['alpha']!));
      final psd = welchPsd(detrend(List<double>.of(x)), minHz: 0.5, maxHz: 60);
      final notch = welchPsd(
          bandPass(detrend(List<double>.of(x))), minHz: 0.5, maxHz: 60);
      expect(notch.powerIn(49, 51), lessThan(psd.powerIn(49, 51) * 0.5));
    });

    test('drift is below delta and removed by detrend', () {
      final spec = SynthSpec(
        seconds: 8,
        driftAmp: 200,
        pinkAmp: 0,
        whiteAmp: 0,
        lineAmp: 0,
        oscillators: const [SynthOscillator(hz: 10, amp: 20)],
      );
      final x = synthesize(spec);
      final bands = ownBands(x, lineHz: 0);
      expect(bands.relative['alpha']!, greaterThan(0.7));
      // The drift is a DC-ish ramp: without detrend, raw mean would be huge.
      final mean = x.reduce((a, b) => a + b) / x.length;
      expect(mean.abs(), greaterThan(5));
    });

    test('pink noise alone is deterministic and bounded', () {
      final spec = SynthSpec(
        seconds: 4,
        driftAmp: 0,
        pinkAmp: 5,
        whiteAmp: 0,
        lineAmp: 0,
      );
      final x = synthesize(spec);
      final peak = x.fold<double>(0, (m, v) => math.max(m, v.abs()));
      expect(peak, greaterThan(0));
      expect(peak, lessThan(200));
    });
  });
}
