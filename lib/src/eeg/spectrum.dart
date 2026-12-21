/// Spectral analysis for RAW_WAVE (`0x80`) samples — pure Dart, no packages.
///
/// The ThinkGear ASIC reports its own 8 band powers (`0x83`) but does not
/// document band edges, window, overlap or filters. This module computes the
/// same kind of numbers from the raw signal with published, reproducible
/// choices so they can be compared against the ASIC and against the
/// literature:
///
///   * detrend (remove mean) + optional notch at 50/60 Hz
///   * Hann window, Welch average with 2 s epochs and 50 % overlap
///   * band powers by integrating the PSD over the standard edges
///
library;

import 'dart:math' as math;


/// Sample rate of RAW_WAVE, Hz.
const double kRawSampleRate = 512.0;

/// Band edges in Hz, closed on the low side and open on the high side.
class BandEdge {
  const BandEdge(this.name, this.lowHz, this.highHz);

  final String name;
  final double lowHz;
  final double highHz;

  @override
  String toString() => '$name ${lowHz.toStringAsFixed(1)}-'
      '${highHz.toStringAsFixed(1)} Hz';
}

/// Standard bands used by Overmind's own pipeline.
const List<BandEdge> kStandardBands = [
  BandEdge('delta', 0.5, 4.0),
  BandEdge('theta', 4.0, 8.0),
  BandEdge('alpha', 8.0, 12.0),
  BandEdge('smr', 12.0, 15.0),
  BandEdge('beta', 15.0, 30.0),
  BandEdge('gamma', 30.0, 45.0),
];

/// In-place radix-2 Cooley–Tukey FFT. [re] and [im] must have the same length,
/// a power of two. `im` is zeroed for a real input.
void fft(List<double> re, List<double> im) {
  final n = re.length;
  if (n != im.length) {
    throw ArgumentError('re and im must have the same length');
  }
  if (n == 0) return;
  if (n & (n - 1) != 0) {
    throw ArgumentError('FFT length must be a power of two, got $n');
  }

  // Bit-reversal permutation.
  var j = 0;
  for (var i = 1; i < n; i++) {
    var bit = n >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i];
      re[i] = re[j];
      re[j] = tr;
      final ti = im[i];
      im[i] = im[j];
      im[j] = ti;
    }
  }

  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * math.pi / len;
    final wRe = math.cos(ang);
    final wIm = math.sin(ang);
    for (var i = 0; i < n; i += len) {
      var curRe = 1.0;
      var curIm = 0.0;
      for (var k = 0; k < len ~/ 2; k++) {
        final uRe = re[i + k];
        final uIm = im[i + k];
        final vRe = re[i + k + len ~/ 2] * curRe - im[i + k + len ~/ 2] * curIm;
        final vIm = re[i + k + len ~/ 2] * curIm + im[i + k + len ~/ 2] * curRe;
        re[i + k] = uRe + vRe;
        im[i + k] = uIm + vIm;
        re[i + k + len ~/ 2] = uRe - vRe;
        im[i + k + len ~/ 2] = uIm - vIm;
        final nextRe = curRe * wRe - curIm * wIm;
        curIm = curRe * wIm + curIm * wRe;
        curRe = nextRe;
      }
    }
  }
}

/// Periodic Hann window of length [n] (normalised so mean square = 0.5).
List<double> hannWindow(int n) => [
      for (var i = 0; i < n; i++)
        0.5 * (1 - math.cos(2 * math.pi * i / n)),
    ];

/// Removes the mean (DC) from [samples] in place and returns it.
List<double> detrend(List<double> samples) {
  if (samples.isEmpty) return samples;
  var mean = 0.0;
  for (final v in samples) {
    mean += v;
  }
  mean /= samples.length;
  for (var i = 0; i < samples.length; i++) {
    samples[i] -= mean;
  }
  return samples;
}

/// Second-order IIR notch (RBJ cookbook) at [f0] Hz with quality factor [q].
///
/// A blink injects huge low-frequency power but nothing at 50/60 Hz; the mains
/// hum is narrow, so a high-Q notch removes it without touching alpha/beta.
/// Returns the filtered copy of [input].
List<double> notchFilter(
  List<double> input, {
  double sampleRate = kRawSampleRate,
  double f0 = 50.0,
  double q = 30.0,
}) {
  final w0 = 2 * math.pi * f0 / sampleRate;
  final alpha = math.sin(w0) / (2 * q);
  final cosW0 = math.cos(w0);

  final b0 = 1.0;
  final b1 = -2 * cosW0;
  final b2 = 1.0;
  final a0 = 1 + alpha;
  final a1 = -2 * cosW0;
  final a2 = 1 - alpha;

  final out = List<double>.filled(input.length, 0);
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
  for (var i = 0; i < input.length; i++) {
    final x0 = input[i];
    final y0 = (b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0;
    out[i] = y0;
    x2 = x1;
    x1 = x0;
    y2 = y1;
    y1 = y0;
  }
  return out;
}

/// Second-order Butterworth band-pass (0.5–45 Hz by default) built as a
/// cascade of a high-pass and a low-pass biquad, to reject drift and the
/// high-frequency tail before computing band powers.
List<double> bandPass(
  List<double> input, {
  double sampleRate = kRawSampleRate,
  double lowHz = 0.5,
  double highHz = 45.0,
}) {
  var out = input;
  if (lowHz > 0) {
    out = _biquad(out, _butterworthCoeffs(sampleRate, lowHz, highPass: true));
  }
  if (highHz > 0 && highHz < sampleRate / 2) {
    out = _biquad(out, _butterworthCoeffs(sampleRate, highHz, highPass: false));
  }
  return out;
}

/// `[b0, b1, b2, a1, a2]` for a Butterworth second-order section (RBJ
/// cookbook with Q = 1/√2).
List<double> _butterworthCoeffs(
  double fs,
  double fc, {
  required bool highPass,
}) {
  final w0 = 2 * math.pi * fc / fs;
  final alpha = math.sin(w0) / math.sqrt2;
  final cosW0 = math.cos(w0);
  final a0 = 1 + alpha;
  final b0 = highPass ? (1 + cosW0) / 2 : (1 - cosW0) / 2;
  final b1 = highPass ? -(1 + cosW0) : (1 - cosW0);
  return [b0 / a0, b1 / a0, b0 / a0, -2 * cosW0 / a0, (1 - alpha) / a0];
}

List<double> _biquad(List<double> input, List<double> c) {
  final b0 = c[0], b1 = c[1], b2 = c[2], a1 = c[3], a2 = c[4];
  final out = List<double>.filled(input.length, 0);
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
  for (var i = 0; i < input.length; i++) {
    final x0 = input[i];
    final y = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    out[i] = y;
    x2 = x1;
    x1 = x0;
    y2 = y1;
    y1 = y;
  }
  return out;
}

/// One Welch estimate: [psd] in units²/Hz and the matching frequency bin
/// centres (`k * fs / n`, k = 0 … n/2).
class Periodogram {
  const Periodogram(this.freqs, this.psd);

  final List<double> freqs;
  final List<double> psd;

  /// Frequency of the largest PSD bin (ignoring DC when [minHz] > 0).
  double peakHz({double minHz = 0.5, double maxHz = 45.0}) {
    var best = -1;
    var bestPower = -1.0;
    for (var i = 0; i < psd.length; i++) {
      final f = freqs[i];
      if (f < minHz || f > maxHz) continue;
      if (psd[i] > bestPower) {
        bestPower = psd[i];
        best = i;
      }
    }
    return best < 0 ? 0 : freqs[best];
  }

  /// Integrates the PSD between [lowHz] and [highHz] (trapezoid over bins
  /// whose centre falls inside the interval).
  double powerIn(double lowHz, double highHz) {
    var sum = 0.0;
    for (var i = 0; i < psd.length; i++) {
      if (freqs[i] >= lowHz && freqs[i] < highHz) {
        final df = i + 1 < freqs.length ? freqs[i + 1] - freqs[i] : freqs[i] - freqs[i - 1];
        sum += psd[i] * df;
      }
    }
    return sum;
  }
}

/// Welch PSD of [samples] (already detrended/filtered if desired).
///
/// [epochSeconds] default 2 s (1024 samples at 512 Hz), [overlap] 0.5, Hann
/// window, averaged over all complete epochs. [samples] shorter than one
/// epoch are zero-padded to one epoch so the call still returns a spectrum;
/// use [hasEnoughData] to decide whether the estimate is meaningful.
Periodogram welchPsd(
  List<double> samples, {
  double sampleRate = kRawSampleRate,
  double epochSeconds = 2.0,
  double overlap = 0.5,
  double minHz = 0.5,
  double maxHz = 45.0,
}) {
  var n = (epochSeconds * sampleRate).round();
  // Round up to a power of two for the radix-2 FFT.
  var fftN = 1;
  while (fftN < n) {
    fftN <<= 1;
  }
  n = fftN;

  final win = hannWindow(n);
  // Window power normalisation: divide by sum(w²) so a sine of amplitude A
  // yields a peak of A²/2 at its bin, independent of window length.
  var winSq = 0.0;
  for (final w in win) {
    winSq += w * w;
  }
  final scale = 2.0 / (sampleRate * winSq);

  final step = math.max(1, (n * (1 - overlap)).round());
  final accum = List<double>.filled(n ~/ 2 + 1, 0);
  var epochs = 0;

  final data = List<double>.of(samples);
  if (data.length < n) {
    data.addAll(List<double>.filled(n - data.length, 0));
  }

  for (var start = 0; start + n <= data.length; start += step) {
    final re = List<double>.filled(n, 0);
    final im = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      re[i] = data[start + i] * win[i];
    }
    fft(re, im);
    for (var k = 0; k <= n ~/ 2; k++) {
      final mag2 = re[k] * re[k] + im[k] * im[k];
      accum[k] += mag2 * scale;
    }
    epochs++;
  }

  final freqs = <double>[];
  final psd = <double>[];
  for (var k = 0; k <= n ~/ 2; k++) {
    final f = k * sampleRate / n;
    if (f < minHz || f > maxHz) continue;
    freqs.add(f);
    psd.add(epochs == 0 ? 0 : accum[k] / epochs);
  }
  return Periodogram(freqs, psd);
}

/// Band powers (absolute, units²) over [kStandardBands], plus relative shares.
class OwnBands {
  const OwnBands(this.absolute, this.relative);

  final Map<String, double> absolute;
  final Map<String, double> relative;

  double operator [](String band) => absolute[band] ?? 0;

  bool get hasSignal => absolute.values.any((v) => v > 0);
}

/// Integrates a Welch [Periodogram] over the standard bands.
OwnBands bandsFromPsd(Periodogram p) {
  final abs = <String, double>{};
  var total = 0.0;
  for (final b in kStandardBands) {
    final power = p.powerIn(b.lowHz, b.highHz);
    abs[b.name] = power;
    total += power;
  }
  final rel = <String, double>{
    for (final e in abs.entries) e.key: total > 0 ? e.value / total : 0.0,
  };
  return OwnBands(abs, rel);
}

/// Full pipeline: detrend → optional notch → optional band-pass → Welch →
/// standard bands. [lineHz] = 50 or 60 (0 disables the notch).
OwnBands ownBands(
  List<double> rawSamples, {
  double sampleRate = kRawSampleRate,
  double lineHz = 50.0,
  double epochSeconds = 2.0,
  double overlap = 0.5,
  bool bandpass = true,
}) {
  if (rawSamples.isEmpty) {
    return OwnBands({for (final b in kStandardBands) b.name: 0.0}, const {});
  }
  var x = detrend(List<double>.of(rawSamples));
  if (lineHz > 0) {
    x = notchFilter(x, sampleRate: sampleRate, f0: lineHz);
  }
  if (bandpass) {
    x = bandPass(x, sampleRate: sampleRate);
  }
  return bandsFromPsd(
      welchPsd(x, sampleRate: sampleRate, epochSeconds: epochSeconds, overlap: overlap));
}

/// True when [samples] covers at least one Welch epoch (2 s at 512 Hz = 1024).
bool hasEnoughData(int sampleCount, {double epochSeconds = 2.0}) =>
    sampleCount >= (epochSeconds * kRawSampleRate).round();
