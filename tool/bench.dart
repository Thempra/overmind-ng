/// Deterministic benchmark and golden-session tool (issue #8).
///
/// Run with:  dart run tool/bench.dart            (table + verification)
///            dart run tool/bench.dart --json     (machine-readable)
///            dart run tool/bench.dart --write-golden
///
/// Everything is pure Dart (no Flutter imports) and seeded, so the numbers are
/// reproducible: the same commit produces the same table.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:overmind/src/eeg/spectrum.dart';
import 'package:overmind/src/eeg/synth_signal.dart';

const String kGoldenDir = 'test/golden';

/// One golden session: the spec is stored in full so anyone can regenerate the
/// input, and the expected numbers are the analytic oscillator powers plus a
/// tolerance.
class GoldenSession {
  const GoldenSession({
    required this.name,
    required this.spec,
    required this.tolerancePct,
    required this.description,
  });

  final String name;
  final SynthSpec spec;
  final double tolerancePct;
  final String description;

  Map<String, dynamic> toJson() => {
        'formatVersion': 1,
        'name': name,
        'description': description,
        'tolerancePct': tolerancePct,
        'spec': {
          'seconds': spec.seconds,
          'sampleRate': spec.sampleRate,
          'seed': spec.seed,
          'driftAmp': spec.driftAmp,
          'driftPeriodSeconds': spec.driftPeriodSeconds,
          'pinkAmp': spec.pinkAmp,
          'whiteAmp': spec.whiteAmp,
          'lineHz': spec.lineHz,
          'lineAmp': spec.lineAmp,
          'oscillators': [
            for (final o in spec.oscillators)
              {'hz': o.hz, 'amp': o.amp, 'phase': o.phase},
          ],
          'blinks': [
            for (final b in spec.blinks)
              {'atSeconds': b.atSeconds, 'amp': b.amp, 'widthSeconds': b.widthSeconds},
          ],
        },
        'expected': {
          'analyticalBandPowers': spec.analyticalBandPowers,
          'analyticalShares': spec.analyticalShares,
        },
      };
}

List<GoldenSession> goldenSessions() => [
      const GoldenSession(
        name: 'alpha_rest',
        description: '10 Hz alpha dominant, clean (no drift/noise)',
        tolerancePct: 20,
        spec: SynthSpec(
          seconds: 8,
          driftAmp: 0,
          pinkAmp: 0,
          whiteAmp: 0,
          lineAmp: 0,
          oscillators: [
            SynthOscillator(hz: 10, amp: 20),
            SynthOscillator(hz: 6, amp: 6),
            SynthOscillator(hz: 20, amp: 5),
          ],
        ),
      ),
      const GoldenSession(
        name: 'beta_engaged',
        description: '20 Hz beta dominant, clean',
        tolerancePct: 20,
        spec: SynthSpec(
          seconds: 8,
          driftAmp: 0,
          pinkAmp: 0,
          whiteAmp: 0,
          lineAmp: 0,
          oscillators: [
            SynthOscillator(hz: 20, amp: 20),
            SynthOscillator(hz: 10, amp: 6),
            SynthOscillator(hz: 6, amp: 4),
          ],
        ),
      ),
      const GoldenSession(
        name: 'resting_realistic',
        description: 'resting with drift, pink + white noise and 50 Hz mains '
            '(noise adds power, so tolerance is wider by design)',
        tolerancePct: 85,
        spec: SynthSpec(
          seconds: 10,
          seed: 20261221,
          driftAmp: 20,
          pinkAmp: 6,
          whiteAmp: 4,
          lineHz: 50,
          lineAmp: 10,
          oscillators: [
            SynthOscillator(hz: 10, amp: 20),
            SynthOscillator(hz: 6, amp: 6),
            SynthOscillator(hz: 20, amp: 5),
          ],
        ),
      ),
      const GoldenSession(
        name: 'blink_artefact',
        description: 'alpha rest with a 300-unit blink at t=4 s; delta must spike',
        tolerancePct: 500,
        spec: SynthSpec(
          seconds: 8,
          driftAmp: 0,
          pinkAmp: 0,
          whiteAmp: 0,
          lineAmp: 0,
          oscillators: [
            SynthOscillator(hz: 10, amp: 20),
            SynthOscillator(hz: 6, amp: 6),
          ],
          blinks: [SynthBlink(atSeconds: 4, amp: 300, widthSeconds: 0.12)],
        ),
      ),
    ];

/// Rebuilds a spec from a golden JSON file.
SynthSpec specFromJson(Map<String, dynamic> j) => SynthSpec(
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

/// Band error vs analytic for one golden session, in percent of analytic.
Map<String, double> bandErrors(GoldenSession g) {
  final x = synthesize(g.spec);
  final own = ownBands(x, lineHz: 50);
  final expected = g.spec.analyticalBandPowers;
  final out = <String, double>{};
  for (final e in expected.entries) {
    if (e.value <= 0) continue;
    out[e.key] = (own[e.key] - e.value).abs() / e.value * 100;
  }
  return out;
}

double _pearson(List<double> xs, List<double> ys) {
  final n = xs.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var num = 0.0, dx = 0.0, dy = 0.0;
  for (var i = 0; i < n; i++) {
    final a = xs[i] - mx;
    final b = ys[i] - my;
    num += a * b;
    dx += a * a;
    dy += b * b;
  }
  if (dx == 0 || dy == 0) return 0;
  return num / math.sqrt(dx * dy);
}

/// "ASIC vs own" proxy: the ASIC is not available offline, so the bench
/// compares the own pipeline against the analytically known oscillator powers
/// (which is what a perfect ASIC would report with the same band edges) over
/// 20 seeds, as a correlation of relative shares.
double shareCorrelationAcrossSeeds() {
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
  return _pearson(aShares, bShares);
}

/// Microseconds for one [ownBands] call over 4 s at 512 Hz, median of [runs].
int ownBandsMicros({int runs = 15}) {
  final x = synthesize(const SynthSpec(seconds: 4, oscillators: [
    SynthOscillator(hz: 10, amp: 20),
  ]));
  final times = <int>[];
  // Warm up the JIT.
  for (var i = 0; i < 3; i++) {
    ownBands(x, lineHz: 50);
  }
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    ownBands(x, lineHz: 50);
    sw.stop();
    times.add(sw.elapsedMicroseconds);
  }
  times.sort();
  return times[times.length ~/ 2];
}

Map<String, dynamic> benchReport() {
  final golden = <String, dynamic>{};
  for (final g in goldenSessions()) {
    final errors = bandErrors(g);
    golden[g.name] = {
      'bandErrorPct': errors,
      'maxErrorPct': errors.values.isEmpty
          ? 0.0
          : errors.values.reduce(math.max),
      'tolerancePct': g.tolerancePct,
      'withinTolerance':
          errors.values.every((e) => e <= g.tolerancePct),
    };
  }
  return {
    'formatVersion': 1,
    'sampleRate': kRawSampleRate,
    'golden': golden,
    'shareCorrelationAcrossSeeds': shareCorrelationAcrossSeeds(),
    'ownBands4sMicros': ownBandsMicros(),
  };
}

void main(List<String> args) {
  if (args.contains('--write-golden')) {
    final dir = Directory(kGoldenDir)..createSync(recursive: true);
    for (final g in goldenSessions()) {
      final file = File('$kGoldenDir/${g.name}.json');
      file.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(g.toJson())}\n');
      stdout.writeln('wrote ${file.path}');
    }
    return;
  }
  final report = benchReport();
  if (args.contains('--json')) {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
    return;
  }
  stdout.writeln('Overmind synthetic bench (issue #8)');
  stdout.writeln('sample rate: ${kRawSampleRate.toStringAsFixed(0)} Hz, '
      'pure Dart, fixed seeds');
  stdout.writeln('');
  stdout.writeln('Golden sessions (band error vs analytic oscillator powers):');
  final golden = report['golden'] as Map<String, dynamic>;
  for (final e in golden.entries) {
    final v = e.value as Map<String, dynamic>;
    final errors = (v['bandErrorPct'] as Map<String, dynamic>)
        .entries
        .map((x) => '${x.key} ${(x.value as num).toStringAsFixed(1)}%')
        .join(', ');
    stdout.writeln('  ${e.key.padRight(18)} '
        'max ${(v['maxErrorPct'] as num).toStringAsFixed(1)}% '
        '(tol ${v['tolerancePct']}%) '
        '${v['withinTolerance'] == true ? 'OK' : 'FAIL'}  [$errors]');
  }
  stdout.writeln('');
  stdout.writeln('Share correlation across 20 seeds (own vs analytic): '
      '${(report['shareCorrelationAcrossSeeds'] as num).toStringAsFixed(5)}');
  stdout.writeln('ownBands(4 s @ 512 Hz) median: '
      '${report['ownBands4sMicros']} µs');
}
