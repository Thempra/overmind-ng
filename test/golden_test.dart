import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/spectrum.dart';
import 'package:overmind/src/eeg/synth_signal.dart';

/// Reads a golden JSON produced by `dart run tool/bench.dart --write-golden`.
Map<String, dynamic> loadGolden(String name) =>
    jsonDecode(File('test/golden/$name.json').readAsStringSync())
        as Map<String, dynamic>;

SynthSpec specOf(Map<String, dynamic> g) {
  final j = g['spec'] as Map<String, dynamic>;
  return SynthSpec(
    seconds: (j['seconds'] as num).toDouble(),
    sampleRate: (j['sampleRate'] as num).toDouble(),
    seed: (j['seed'] as num).toInt(),
    driftAmp: (j['driftAmp'] as num).toDouble(),
    driftPeriodSeconds: (j['driftPeriodSeconds'] as num).toDouble(),
    pinkAmp: (j['pinkAmp'] as num).toDouble(),
    whiteAmp: (j['whiteAmp'] as num).toDouble(),
    lineHz: (j['lineHz'] as num).toDouble(),
    lineAmp: (j['lineAmp'] as num).toDouble(),
    oscillators: [
      for (final o in (j['oscillators'] as List))
        SynthOscillator(
          hz: (o['hz'] as num).toDouble(),
          amp: (o['amp'] as num).toDouble(),
          phase: (o['phase'] as num?)?.toDouble() ?? 0,
        ),
    ],
    blinks: [
      for (final b in (j['blinks'] as List))
        SynthBlink(
          atSeconds: (b['atSeconds'] as num).toDouble(),
          amp: (b['amp'] as num).toDouble(),
          widthSeconds: (b['widthSeconds'] as num).toDouble(),
        ),
    ],
  );
}

void main() {
  final names = [
    'alpha_rest',
    'beta_engaged',
    'resting_realistic',
    'blink_artefact',
  ];

  group('golden sessions', () {
    for (final name in names) {
      test('$name reproduces the stored input and stays within tolerance', () {
        final g = loadGolden(name);
        final spec = specOf(g);
        final expected =
            (g['expected'] as Map<String, dynamic>)['analyticalBandPowers']
                as Map<String, dynamic>;
        final tol = (g['tolerancePct'] as num).toDouble();
        final x = synthesize(spec);
        final own = ownBands(x, lineHz: 50);
        for (final e in expected.entries) {
          final want = (e.value as num).toDouble();
          if (want <= 0) continue;
          final err = (own[e.key] - want).abs() / want * 100;
          expect(err, lessThanOrEqualTo(tol),
              reason: '$name band ${e.key}: err ${err.toStringAsFixed(1)}% '
                  '> tol ${tol.toStringAsFixed(0)}%');
        }
        // Determinism: regenerating gives bit-identical samples.
        expect(x, orderedEquals(synthesize(spec)));
      });
    }

    test('every golden file has the same shape', () {
      for (final name in names) {
        final g = loadGolden(name);
        expect(g['formatVersion'], 1);
        expect(g['spec'], isA<Map>());
        expect((g['expected'] as Map)['analyticalBandPowers'], isA<Map>());
      }
    });
  });

  group('bench regression thresholds', () {
    test('share correlation across seeds stays above 0.99', () {
      // Mirrors tool/bench.dart shareCorrelationAcrossSeeds().
      final aShares = <double>[];
      final bShares = <double>[];
      for (var s = 1; s <= 20; s++) {
        final spec = SynthSpec(
          seconds: 6,
          seed: s * 101,
          driftAmp: 10,
          pinkAmp: 3,
          whiteAmp: 2,
          lineAmp: 5,
          oscillators: [
            SynthOscillator(hz: 10, amp: 10 + s.toDouble()),
            SynthOscillator(hz: 20, amp: 5 + (20 - s).toDouble() * 0.5),
            SynthOscillator(hz: 6, amp: 4),
          ],
        );
        final x = synthesize(spec);
        final own = ownBands(x, lineHz: 50);
        final expected = spec.analyticalShares;
        for (final band in ['theta', 'alpha', 'beta']) {
          aShares.add(own.relative[band] ?? 0);
          bShares.add(expected[band] ?? 0);
        }
      }
      final n = aShares.length;
      final mx = aShares.reduce((a, b) => a + b) / n;
      final my = bShares.reduce((a, b) => a + b) / n;
      var num = 0.0, dx = 0.0, dy = 0.0;
      for (var i = 0; i < n; i++) {
        final a = aShares[i] - mx, b = bShares[i] - my;
        num += a * b;
        dx += a * a;
        dy += b * b;
      }
      final r = num / math.sqrt(dx * dy);
      expect(r, greaterThan(0.99));
    });

    test('own pipeline stays cheap enough for the 1 Hz tick (< 20 ms)', () {
      final x = synthesize(const SynthSpec(
        seconds: 4,
        oscillators: [SynthOscillator(hz: 10, amp: 20)],
      ));
      final sw = Stopwatch()..start();
      ownBands(x, lineHz: 50);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(20));
    });
  });
}
