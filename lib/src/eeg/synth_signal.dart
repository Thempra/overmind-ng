/// Deterministic synthetic EEG generator for the reproducible test bench
/// (issue #8).
///
/// Pure Dart, no packages, fixed seed: the same [SynthSpec] always yields the
/// same [List<double>] at 512 Hz, so golden sessions and benchmarks are
/// comparable across runs, machines and refactors.
///
/// The signal is a sum of
///   * oscillators (a sine of amplitude A puts A²/2 of power in its band),
///   * a slow drift (a sub-delta ramp: must be removed by detrend/band-pass),
///   * 1/f ("pink") noise,
///   * white noise,
///   * blinks (large positive low-frequency bumps),
///   * mains line noise at 50 or 60 Hz.
library;

import 'dart:math' as math;

import 'spectrum.dart';

/// One sine component: [hz] and peak amplitude [amp] (same units as samples).
class SynthOscillator {
  const SynthOscillator({required this.hz, required this.amp, this.phase = 0});

  final double hz;
  final double amp;
  final double phase;
}

/// A blink: a positive bell of [amp] centred at [atSeconds] with half-width
/// [widthSeconds] (both in seconds).
class SynthBlink {
  const SynthBlink({
    required this.atSeconds,
    this.amp = 300,
    this.widthSeconds = 0.12,
  });

  final double atSeconds;
  final double amp;
  final double widthSeconds;
}

/// Complete description of a synthetic recording.
class SynthSpec {
  const SynthSpec({
    this.seconds = 8.0,
    this.sampleRate = kRawSampleRate,
    this.seed = 20261221,
    this.oscillators = const [],
    this.driftAmp = 20,
    this.driftPeriodSeconds = 30,
    this.pinkAmp = 6,
    this.whiteAmp = 4,
    this.lineHz = 50,
    this.lineAmp = 0,
    this.blinks = const [],
  });

  final double seconds;
  final double sampleRate;
  final int seed;
  final List<SynthOscillator> oscillators;
  final double driftAmp;
  final double driftPeriodSeconds;
  final double pinkAmp;
  final double whiteAmp;
  final double lineHz;
  final double lineAmp;
  final List<SynthBlink> blinks;

  /// Expected absolute band powers (units²) from the oscillators alone,
  /// analytically: every oscillator inside [low, high) contributes A²/2.
  Map<String, double> get analyticalBandPowers {
    final out = <String, double>{for (final b in kStandardBands) b.name: 0.0};
    for (final o in oscillators) {
      for (final b in kStandardBands) {
        if (o.hz >= b.lowHz && o.hz < b.highHz) {
          out[b.name] = out[b.name]! + o.amp * o.amp / 2;
        }
      }
    }
    return out;
  }

  /// Expected relative shares from the oscillators alone.
  Map<String, double> get analyticalShares {
    final abs = analyticalBandPowers;
    final total = abs.values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return {for (final k in abs.keys) k: 0.0};
    return {for (final e in abs.entries) e.key: e.value / total};
  }

  SynthSpec copyWith({
    double? seconds,
    int? seed,
    List<SynthOscillator>? oscillators,
    double? driftAmp,
    double? pinkAmp,
    double? whiteAmp,
    double? lineHz,
    double? lineAmp,
    List<SynthBlink>? blinks,
  }) =>
      SynthSpec(
        seconds: seconds ?? this.seconds,
        sampleRate: sampleRate,
        seed: seed ?? this.seed,
        oscillators: oscillators ?? this.oscillators,
        driftAmp: driftAmp ?? this.driftAmp,
        driftPeriodSeconds: driftPeriodSeconds,
        pinkAmp: pinkAmp ?? this.pinkAmp,
        whiteAmp: whiteAmp ?? this.whiteAmp,
        lineHz: lineHz ?? this.lineHz,
        lineAmp: lineAmp ?? this.lineAmp,
        blinks: blinks ?? this.blinks,
      );
}

/// Generates the signal described by [spec]. Deterministic: a fixed seed and
/// spec produce bit-identical output.
List<double> synthesize(SynthSpec spec) {
  final n = (spec.seconds * spec.sampleRate).round();
  final out = List<double>.filled(n, 0);
  final rng = math.Random(spec.seed);
  final fs = spec.sampleRate;

  // Oscillators.
  for (final o in spec.oscillators) {
    final w = 2 * math.pi * o.hz / fs;
    for (var i = 0; i < n; i++) {
      out[i] += o.amp * math.sin(w * i + o.phase);
    }
  }

  // Slow drift: a raised cosine of period driftPeriodSeconds.
  if (spec.driftAmp != 0 && spec.driftPeriodSeconds > 0) {
    for (var i = 0; i < n; i++) {
      final t = i / fs;
      out[i] +=
          spec.driftAmp * math.cos(2 * math.pi * t / spec.driftPeriodSeconds);
    }
  }

  // Pink (1/f) noise: Voss–McCartney over 6 octaves of a slow random walk.
  if (spec.pinkAmp > 0) {
    const octaves = 6;
    final rows = List<double>.filled(octaves, 0);
    for (var r = 0; r < octaves; r++) {
      rows[r] = rng.nextDouble() * 2 - 1;
    }
    final perStep = fs / (1 << octaves); // samples between updates
    var acc = 0.0;
    for (var r = 0; r < octaves; r++) {
      acc += rows[r];
    }
    var nextUpdate = 0.0;
    for (var i = 0; i < n; i++) {
      if (i >= nextUpdate) {
        // Update the fastest clock each step and slower ones geometrically.
        var changed = 0;
        for (var r = 0; r < octaves; r++) {
          if (i % (1 << r) == 0) {
            acc -= rows[r];
            rows[r] = rng.nextDouble() * 2 - 1;
            acc += rows[r];
            changed++;
          }
        }
        nextUpdate = i + perStep;
        if (changed == 0) nextUpdate = i + 1;
      }
      out[i] += spec.pinkAmp * (acc / octaves) * 4;
    }
  }

  // White noise, uniform in [-1, 1] scaled by whiteAmp / sqrt(3) for unit RMS
  // when whiteAmp is the standard deviation.
  if (spec.whiteAmp > 0) {
    final scale = spec.whiteAmp * math.sqrt(3);
    for (var i = 0; i < n; i++) {
      out[i] += (rng.nextDouble() * 2 - 1) * scale;
    }
  }

  // Mains line noise.
  if (spec.lineAmp > 0 && spec.lineHz > 0) {
    final w = 2 * math.pi * spec.lineHz / fs;
    for (var i = 0; i < n; i++) {
      out[i] += spec.lineAmp * math.sin(w * i);
    }
  }

  // Blinks: positive Gaussians.
  for (final b in spec.blinks) {
    final centre = b.atSeconds;
    final sigma = b.widthSeconds;
    final from = ((centre - 4 * sigma) * fs).floor().clamp(0, n);
    final to = ((centre + 4 * sigma) * fs).ceil().clamp(0, n);
    for (var i = from; i < to; i++) {
      final t = i / fs - centre;
      out[i] += b.amp * math.exp(-(t * t) / (2 * sigma * sigma));
    }
  }

  return out;
}

/// Convenience: a "resting" spec with alpha 10 Hz dominant.
SynthSpec restingSpec({int seed = 20261221}) => SynthSpec(
      seed: seed,
      oscillators: const [
        SynthOscillator(hz: 10.0, amp: 20), // alpha
        SynthOscillator(hz: 6.0, amp: 6), // theta
        SynthOscillator(hz: 20.0, amp: 5), // beta
      ],
    );

/// Convenience: an "engaged" spec with beta 20 Hz dominant.
SynthSpec engagedSpec({int seed = 20261221}) => SynthSpec(
      seed: seed,
      oscillators: const [
        SynthOscillator(hz: 20.0, amp: 20), // beta
        SynthOscillator(hz: 10.0, amp: 6), // alpha
        SynthOscillator(hz: 6.0, amp: 4), // theta
      ],
    );
