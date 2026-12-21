import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/spectrum.dart';

/// Sum of sines at [freqs] with unit-ish amplitudes; [n] samples at [fs].
List<double> tone(double f, {int n = 4096, double fs = 512, double amp = 100}) =>
    [for (var i = 0; i < n; i++) amp * math.sin(2 * math.pi * f * i / fs)];

void main() {
  group('fft', () {
    test('DC input gives a spike at bin 0 only', () {
      final re = List<double>.filled(8, 1)..fillRange(0, 8, 1);
      final im = List<double>.filled(8, 0);
      fft(re, im);
      expect(re[0], closeTo(8, 1e-9));
      for (var k = 1; k < 8; k++) {
        expect(re[k], closeTo(0, 1e-9));
        expect(im[k], closeTo(0, 1e-9));
      }
    });

    test('sinusoid at bin 2 of 16', () {
      const n = 16;
      final re = [for (var i = 0; i < n; i++) math.sin(2 * math.pi * 2 * i / n)];
      final im = List<double>.filled(n, 0);
      fft(re, im);
      final mag = [for (var k = 0; k < n; k++) math.sqrt(re[k] * re[k] + im[k] * im[k])];
      expect(mag[2], closeTo(n / 2, 1e-6));
      for (var k = 0; k < n; k++) {
        if (k == 2 || k == n - 2) continue;
        expect(mag[k], closeTo(0, 1e-6), reason: 'bin $k');
      }
    });

    test('rejects non power-of-two length', () {
      expect(() => fft(List.filled(3, 0), List.filled(3, 0)), throwsArgumentError);
    });
  });

  group('Welch PSD', () {
    test('a 10 Hz sine peaks at 10 Hz within 0.1 Hz and power ∝ amplitude²', () {
      final p100 = welchPsd(detrend(tone(10, amp: 100)));
      final p200 = welchPsd(detrend(tone(10, amp: 200)));
      expect(p100.peakHz(), closeTo(10, 0.1));
      final p1 = p100.powerIn(8, 12);
      final p2 = p200.powerIn(8, 12);
      expect(p2 / p1, closeTo(4, 0.05), reason: 'power scales with amplitude²');
    });

    test('power of a unit-amplitude sine is A²/2 in the band', () {
      final p = welchPsd(detrend(tone(10, amp: 1)));
      expect(p.powerIn(8, 12), closeTo(0.5, 0.05));
    });

    test('detrend removes DC so a constant offset does not leak', () {
      final dc = List<double>.filled(4096, 1000);
      final p = welchPsd(detrend(dc));
      expect(p.powerIn(0.5, 45), closeTo(0, 1e-6));
    });

    test('power outside the tone band is negligible', () {
      final p = welchPsd(detrend(tone(10)));
      expect(p.powerIn(15, 30), lessThan(p.powerIn(8, 12) * 1e-3));
    });
  });

  group('notch', () {
    test('attenuates 50 Hz and leaves 10 Hz almost untouched', () {
      final fs = 512.0;
      List<double> mix(double f) => [for (var i = 0; i < 2048; i++)
          math.sin(2 * math.pi * f * i / fs)];
      final h50 = notchFilter(mix(50), sampleRate: fs, f0: 50);
      final h10 = notchFilter(mix(10), sampleRate: fs, f0: 50);
      double rms(List<double> x) {
        var s = 0.0;
        for (final v in x.skip(512)) {
          s += v * v;
        }
        return math.sqrt(s / (x.length - 512));
      }
      expect(rms(h50), lessThan(rms(mix(50)) * 0.1));
      expect(rms(h10), greaterThan(rms(mix(10)) * 0.95));
    });

    test('60 Hz notch is independent of the 50 Hz one', () {
      final x = [for (var i = 0; i < 2048; i++)
        math.sin(2 * math.pi * 60 * i / 512)];
      final y = notchFilter(x, f0: 50);
      var s = 0.0;
      for (final v in y.skip(512)) {
        s += v * v;
      }
      expect(math.sqrt(s / (y.length - 512)), greaterThan(0.5));
    });
  });

  group('ownBands', () {
    test('a 10 Hz tone lands in alpha, not in beta/delta', () {
      final b = ownBands(tone(10), lineHz: 0);
      expect(b['alpha'], greaterThan(b['beta'] * 10));
      expect(b['alpha'], greaterThan(b['delta'] * 10));
      expect(b.relative['alpha']! > 0.9, isTrue);
    });

    test('a 20 Hz tone lands in beta', () {
      final b = ownBands(tone(20), lineHz: 0);
      expect(b.relative['beta']! > 0.9, isTrue);
    });

    test('a 2 Hz tone lands in delta', () {
      final b = ownBands(tone(2), lineHz: 0);
      expect(b.relative['delta']! > 0.5, isTrue);
    });

    test('relative shares sum to 1', () {
      final b = ownBands(tone(10), lineHz: 0);
      final sum = b.relative.values.fold<double>(0, (a, c) => a + c);
      expect(sum, closeTo(1, 1e-6));
    });

    test('empty input yields zeros, not NaN', () {
      final b = ownBands(const []);
      expect(b.absolute.values.every((v) => v == 0), isTrue);
      expect(b.hasSignal, isFalse);
    });

    test('short input is zero-padded, not a crash', () {
      final b = ownBands(tone(10, n: 100), lineHz: 0);
      expect(b.absolute.values.every((v) => v.isFinite), isTrue);
    });

    test('hasEnoughData requires one 2 s epoch at 512 Hz', () {
      expect(hasEnoughData(1023), isFalse);
      expect(hasEnoughData(1024), isTrue);
    });
  });
}
