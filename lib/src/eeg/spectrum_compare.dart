import 'dart:math' as math;

/// Agreement statistics between two estimates of the same quantity, used to
/// compare the ThinkGear ASIC band powers (`0x83`) with Overmind's own
/// spectral pipeline (`lib/src/eeg/spectrum.dart`).
///
/// The two systems use different, undocumented gains, so only **relative**
/// band shares are comparable. On those we report:
///
///  * Pearson `r` over time (does the ASIC track our numbers?)
///  * Bland–Altman on `log10(own / asic)`: `bias` (mean log ratio) and the
///    95 % limits of agreement `bias ± 1.96 sd`. Bias is in decades, so 0.3
///    means a factor of 2.
class AgreementStats {
  const AgreementStats({
    required this.n,
    required this.r,
    required this.bias,
    required this.sd,
  });

  final int n;
  final double r;
  final double bias;
  final double sd;

  double get lowerLoA => bias - 1.96 * sd;
  double get upperLoA => bias + 1.96 * sd;

  bool get usable => n >= 3 && r.isFinite && bias.isFinite;
}

AgreementStats? agreement(List<double> a, List<double> b) {
  if (a.length != b.length || a.length < 3) return null;
  final n = a.length;
  final meanA = a.fold<double>(0, (s, v) => s + v) / n;
  final meanB = b.fold<double>(0, (s, v) => s + v) / n;
  var sxy = 0.0, sxx = 0.0, syy = 0.0;
  for (var i = 0; i < n; i++) {
    final da = a[i] - meanA;
    final db = b[i] - meanB;
    sxy += da * db;
    sxx += da * da;
    syy += db * db;
  }
  final r = sxx == 0 || syy == 0 ? 0.0 : sxy / math.sqrt(sxx * syy);

  // Bland–Altman on log ratios, only where both values are positive.
  final diffs = <double>[];
  for (var i = 0; i < n; i++) {
    if (a[i] > 0 && b[i] > 0) diffs.add(math.log(b[i] / a[i]) / math.ln10);
  }
  if (diffs.isEmpty) return AgreementStats(n: n, r: r, bias: double.nan, sd: double.nan);
  final bias = diffs.fold<double>(0, (s, v) => s + v) / diffs.length;
  var ss = 0.0;
  for (final d in diffs) {
    ss += (d - bias) * (d - bias);
  }
  final sd = diffs.length > 1 ? math.sqrt(ss / (diffs.length - 1)) : 0.0;
  return AgreementStats(n: n, r: r, bias: bias, sd: sd);
}

/// Pairs the 8 ASIC bands with the 6 bands of the own pipeline.
///
/// ASIC splits alpha, beta and gamma in low/high, so the matching own band is
/// the sum of the two halves. `smr` (12–15 Hz) has no ASIC counterpart and is
/// deliberately not compared.
const Map<String, List<String>> kAsicToOwnBands = {
  'delta': ['delta'],
  'theta': ['theta'],
  'alpha': ['alpha_low', 'alpha_high'],
  'beta': ['beta_low', 'beta_high'],
  'gamma': ['gamma_low', 'gamma_high'],
};

/// Builds relative shares for the ASIC bands from raw `0x83` values
/// (`rawDelta … rawHighGamma` in [EegData]), keyed like the right-hand side
/// of [kAsicToOwnBands] (`delta`, `theta`, `alpha`, `beta`, `gamma`).
Map<String, double> asicRelativeShares({
  required double delta,
  required double theta,
  required double alphaLow,
  required double alphaHigh,
  required double betaLow,
  required double betaHigh,
  required double gammaLow,
  required double gammaHigh,
}) {
  final abs = {
    'delta': delta,
    'theta': theta,
    'alpha': alphaLow + alphaHigh,
    'beta': betaLow + betaHigh,
    'gamma': gammaLow + gammaHigh,
  };
  final total = abs.values.fold<double>(0, (s, v) => s + v);
  return {
    for (final e in abs.entries) e.key: total > 0 ? e.value / total : 0.0,
  };
}

/// Relative shares for the matching own bands, derived from [OwnBands.relative]
/// (6 bands) by summing the halves.
Map<String, double> ownRelativeShares(Map<String, double> relative) {
  final alpha = (relative['alpha'] ?? 0);
  final out = {
    'delta': relative['delta'] ?? 0,
    'theta': relative['theta'] ?? 0,
    'alpha': alpha,
    'beta': relative['beta'] ?? 0,
    'gamma': relative['gamma'] ?? 0,
  };
  final total = out.values.fold<double>(0, (s, v) => s + v);
  return {
    for (final e in out.entries) e.key: total > 0 ? e.value / total : 0.0,
  };
}
