import 'dart:math' as math;

import 'eeg_data.dart';
import 'signal_quality.dart';

/// Las 8 bandas del `ASIC_EEG_POWER` (código ThinkGear `0x83`), en las unidades
/// crudas del chip.
///
/// Son **adimensionales**: no representan µV² y no son comparables entre
/// personas ni entre sesiones. Lo único interpretable son sus **ratios**, y de
/// ahí sale todo este fichero. (Los getters `delta`…`hgamma` de [EegData] pasan
/// por una normalización heredada del proyecto Java original, `1/raw`, que
/// invierte la escala; para ratios no sirve y por eso aquí se usan los `raw*`.)
class BandPowers {
  const BandPowers({
    required this.delta,
    required this.theta,
    required this.lowAlpha,
    required this.highAlpha,
    required this.lowBeta,
    required this.highBeta,
    required this.lowGamma,
    required this.highGamma,
  });

  factory BandPowers.fromEeg(EegData eeg) => BandPowers(
        delta: eeg.rawDelta,
        theta: eeg.rawTheta,
        lowAlpha: eeg.rawLowAlpha,
        highAlpha: eeg.rawHighAlpha,
        lowBeta: eeg.rawLowBeta,
        highBeta: eeg.rawHighBeta,
        lowGamma: eeg.rawLowGamma,
        highGamma: eeg.rawHighGamma,
      );

  static const empty = BandPowers(
    delta: 0,
    theta: 0,
    lowAlpha: 0,
    highAlpha: 0,
    lowBeta: 0,
    highBeta: 0,
    lowGamma: 0,
    highGamma: 0,
  );

  final double delta;
  final double theta;
  final double lowAlpha;
  final double highAlpha;
  final double lowBeta;
  final double highBeta;
  final double lowGamma;
  final double highGamma;

  double get alpha => lowAlpha + highAlpha;
  double get beta => lowBeta + highBeta;
  double get gamma => lowGamma + highGamma;

  double get total => delta + theta + alpha + beta + gamma;

  /// Hay algo que medir (contacto y paquete `0x83` presentes).
  bool get hasSignal => total > 0 && delta >= 0 && beta >= 0 && alpha >= 0;

  /// Potencia relativa de cada banda; suma 1 cuando [hasSignal].
  Map<String, double> get relative {
    final t = total;
    if (t <= 0) return const {};
    return {
      'delta': delta / t,
      'theta': theta / t,
      'alpha': alpha / t,
      'beta': beta / t,
      'gamma': gamma / t,
    };
  }

  /// Índice de engagement de Pope (NASA Langley, 1995): `β / (α + θ)`.
  ///
  /// Es la métrica estándar para estimar atención con bandas relativas y, al
  /// ser un cociente, cancela la ganancia del electrodo y la impedancia.
  double get engagementRatio {
    final denom = alpha + theta;
    if (denom <= 0) return 0;
    return beta / denom;
  }

  /// Espejo del anterior: `(α + θ) / β`, alto cuando domina la actividad lenta.
  double get relaxRatio {
    final denom = beta;
    if (denom <= 0) return 0;
    return (alpha + theta) / denom;
  }

  @override
  String toString() =>
      'BandPowers(δ=$delta, θ=$theta, α=$alpha, β=$beta, γ=$gamma)';
}

/// Why an epoch was accepted or rejected for the baseline (issue #5).
enum EpochRejection {
  /// Accepted.
  none,
  /// No contact / no packet yet.
  noSignal,
  /// `poorSignal` worse than [EpochQuality.poorSignalMax].
  poorContact,
  /// A band power is zero or negative: the `0x83` packet is not usable.
  invalidBand,
  /// Delta dominates (relative share above [EpochQuality.deltaDominance]):
  /// characteristic of a blink or movement artefact.
  artefact,
  /// The ratio is far from the running median compared to the spread — the
  /// robust outlier rule used for baseline learning.
  outlier,
}

extension EpochRejectionId on EpochRejection {
  String get id => switch (this) {
        EpochRejection.none => 'ok',
        EpochRejection.noSignal => 'no_signal',
        EpochRejection.poorContact => 'poor_contact',
        EpochRejection.invalidBand => 'invalid_band',
        EpochRejection.artefact => 'artefact',
        EpochRejection.outlier => 'outlier',
      };
}

/// Per-epoch screening before a sample is allowed to feed the baseline.
///
/// A blink multiplies delta by ~10×; if those epochs enter the median/MAD the
/// reference drifts. The screen is cheap and deterministic (no random) so it
/// can be unit-tested and applied live at 1 Hz.
class EpochQuality {
  const EpochQuality({
    this.poorSignalMax = kSignalGoodMax,
    this.deltaDominance = 0.85,
    this.outlierSigmas = 4.0,
    this.minEpochsForOutlier = 4,
  });

  /// `poorSignal` (0 = perfect, 200 = no contact) above which the epoch is
  /// rejected. Default is the "good" threshold of `signal_quality.dart`.
  final int poorSignalMax;

  /// Reject when `delta / total` exceeds this (blink/movement dominance).
  final double deltaDominance;

  /// Reject when the log-ratio deviates more than this many robust sigmas
  /// from the running median.
  final double outlierSigmas;

  /// Don't apply the outlier rule until there are this many samples, or a
  /// single early sample would be rejected against itself.
  final int minEpochsForOutlier;
}

/// Result of screening one epoch.
class EpochScreen {
  const EpochScreen(this.rejection, this.score);

  /// [EpochRejection.none] when the epoch is usable.
  final EpochRejection rejection;

  /// 0..1 quality of the epoch: contact (*0.6) and band sanity (*0.4).
  /// Only meaningful for display; acceptance is [rejection].
  final double score;

  bool get accepted => rejection == EpochRejection.none;
}

/// 95 % bootstrap confidence interval of a median.
class MedianCI {
  const MedianCI({required this.median, required this.low, required this.high});

  final double median;
  final double low;
  final double high;

  double get halfWidth => (high - low) / 2;

  @override
  String toString() =>
      'median=${median.toStringAsFixed(3)} CI95=[${low.toStringAsFixed(3)}, ${high.toStringAsFixed(3)}]';
}

/// Deterministic bootstrap of the median of [values] (fixed seed, 400
/// resamples). Returns null when there are fewer than 3 values.
MedianCI? bootstrapMedianCI(
  List<double> values, {
  int resamples = 400,
  int seed = 20261221,
}) {
  if (values.length < 3) return null;
  final rng = math.Random(seed);
  final median = BandBaseline._median(values);
  final meds = List<double>.filled(resamples, 0);
  final sample = List<double>.filled(values.length, 0);
  for (var r = 0; r < resamples; r++) {
    for (var i = 0; i < sample.length; i++) {
      sample[i] = values[rng.nextInt(values.length)];
    }
    meds[r] = BandBaseline._median(sample);
  }
  meds.sort();
  final lo = meds[(0.025 * resamples).floor()];
  final hi = meds[(0.975 * resamples).ceil() - 1];
  return MedianCI(median: median, low: lo, high: hi);
}

/// Línea base adaptativa de los ratios de banda, por sesión.
///
/// Acumula las primeras [target] muestras válidas y calcula mediana y MAD de
/// `log(ratio)`. Después **se congela**: si siguiera adaptándose, el jugador
/// podría entrenar el umbral moviendo la cabeza.
///
/// Mediana y MAD, no media y desviación típica: un parpadeo mete picos de 10×
/// en delta y con media la línea base queda inservible en dos parpadeos.
class BandBaseline {
  BandBaseline({this.target = defaultTarget, EpochQuality? epochQuality})
      : quality = epochQuality ?? const EpochQuality();

  static const defaultTarget = 20;

  /// Desviación mínima en unidades logarítmicas. Sin este suelo, un MAD de 0
  /// (muestras idénticas, típico en simulación) haría explotar el z-score.
  static const minSpreadLog = 0.25;

  /// Ganancia de la sigmoide: con `k≈1.4` una caída del 50 % en el ratio
  /// (log ≈ −0.69) lleva el puntaje a ~6/100, y doblarlo lo lleva a ~88.
  static const gain = 1.4;

  final int target;

  /// Screening rules applied to every sample (issue #5).
  final EpochQuality quality;

  final List<double> _logEngage = [];
  final List<double> _logRelax = [];

  bool get isReady => _logEngage.length >= target;
  int get samples => _logEngage.length;
  int get remaining => math.max(0, target - _logEngage.length);

  /// Epochs offered to [add] since [reset] and how many were used/rejected.
  int get offered => _accepted + _rejected;
  int get accepted => _accepted;
  int get rejected => _rejected;
  int _accepted = 0;
  int _rejected = 0;

  /// Last rejection reason (none once an epoch was accepted).
  EpochRejection get lastRejection => _lastRejection;
  EpochRejection _lastRejection = EpochRejection.none;

  final Map<EpochRejection, int> _rejectionCounts = {};

  /// How many epochs were rejected for each reason.
  Map<EpochRejection, int> get rejectionCounts =>
      Map.unmodifiable(_rejectionCounts);

  /// 95 % CI of the log-ratio median for engagement (n>=3), else null.
  MedianCI? get engagementCI => bootstrapMedianCI(_logEngage);

  MedianCI? get relaxCI => bootstrapMedianCI(_logRelax);

  /// Score confidence 0..1 from the CI half-width: 1 when the interval is
  /// narrow (< 0.1 decade), 0 when it spans more than 1 decade. Null while
  /// calibrating.
  double? get confidence {
    final ci = engagementCI;
    if (ci == null) return null;
    return (1 - ci.halfWidth / 1.0).clamp(0.0, 1.0).toDouble();
  }

  /// Screens an epoch without touching the baseline.
  EpochScreen evaluate(BandPowers p, {int poorSignal = 0}) {
    final contact = (1 - poorSignal / 200).clamp(0.0, 1.0).toDouble();
    if (!p.hasSignal) {
      return EpochScreen(EpochRejection.noSignal, 0);
    }
    final anyZero = p.delta <= 0 ||
        p.theta <= 0 ||
        p.alpha <= 0 ||
        p.beta <= 0 ||
        p.gamma <= 0;
    if (anyZero) {
      return EpochScreen(EpochRejection.invalidBand, 0.1 * contact);
    }
    if (poorSignal > quality.poorSignalMax) {
      return EpochScreen(EpochRejection.poorContact, contact);
    }
    final deltaShare = p.delta / p.total;
    if (deltaShare > quality.deltaDominance) {
      return EpochScreen(EpochRejection.artefact, 0.3 * contact);
    }
    final e = p.engagementRatio;
    final r = p.relaxRatio;
    if (e <= 0 || r <= 0) {
      return EpochScreen(EpochRejection.invalidBand, 0.1 * contact);
    }
    // Outlier rule only once the running reference exists.
    if (_logEngage.length >= quality.minEpochsForOutlier) {
      final medE = _medianEngage!;
      final sdE = _spreadEngage!;
      final medR = _medianRelax!;
      final sdR = _spreadRelax!;
      final zE = (math.log(e) - medE).abs() / sdE;
      final zR = (math.log(r) - medR).abs() / sdR;
      if (zE > quality.outlierSigmas || zR > quality.outlierSigmas) {
        return EpochScreen(EpochRejection.outlier, 0.5 * contact);
      }
    }
    // Score: contact weighted 0.6, band spread sanity 0.4.
    final balance = 1 - (deltaShare - 0.4).abs().clamp(0.0, 1.0).toDouble();
    return EpochScreen(
        EpochRejection.none, 0.6 * contact + 0.4 * balance);
  }

  void reset() {
    _logEngage.clear();
    _logRelax.clear();
    _accepted = 0;
    _rejected = 0;
    _lastRejection = EpochRejection.none;
    _rejectionCounts.clear();
  }

  /// Añade una muestra. Ignora las que no tienen señal (sin contacto), para no
  /// contaminar la línea base con ceros.
  void add(BandPowers p, {int poorSignal = 0}) {
    if (isReady) return;
    final screen = evaluate(p, poorSignal: poorSignal);
    if (!screen.accepted) {
      _rejected++;
      _lastRejection = screen.rejection;
      _rejectionCounts[screen.rejection] =
          (_rejectionCounts[screen.rejection] ?? 0) + 1;
      return;
    }
    _accepted++;
    _lastRejection = EpochRejection.none;
    _logEngage.add(math.log(p.engagementRatio));
    _logRelax.add(math.log(p.relaxRatio));
  }

  double? get _medianEngage =>
      _logEngage.isEmpty ? null : _median(_logEngage);

  double? get _medianRelax => _logRelax.isEmpty ? null : _median(_logRelax);

  double? get _spreadEngage => _spread(_logEngage);

  double? get _spreadRelax => _spread(_logRelax);

  /// Puntaje 0-100 de engagement, o `null` mientras calibra.
  double? scoreEngagement(BandPowers p) =>
      _score(p.engagementRatio, _medianEngage, _spreadEngage);

  /// Puntaje 0-100 de calma, o `null` mientras calibra.
  double? scoreRelax(BandPowers p) =>
      _score(p.relaxRatio, _medianRelax, _spreadRelax);

  double? _score(double ratio, double? median, double? spread) {
    if (median == null || spread == null || ratio <= 0) return null;
    final z = (math.log(ratio) - median) / spread;
    return 100 / (1 + math.exp(-gain * z));
  }

  static double _median(List<double> values) {
    final sorted = List<double>.of(values)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2;
  }

  static double? _spread(List<double> values) {
    if (values.isEmpty) return null;
    final med = _median(values);
    final deviations = values.map((v) => (v - med).abs()).toList();
    final mad = _median(deviations);
    return math.max(1.4826 * mad, minSpreadLog);
  }

  Map<String, dynamic> toJson() => {
        'target': target,
        'samples': samples,
        'logEngage': List<double>.of(_logEngage),
        'logRelax': List<double>.of(_logRelax),
        'accepted': _accepted,
        'rejected': _rejected,
        'rejections': {
          for (final e in _rejectionCounts.entries) e.key.id: e.value,
        },
      };

  static BandBaseline fromJson(Map<String, dynamic> json) {
    final target = (json['target'] as num?)?.toInt() ?? defaultTarget;
    final b = BandBaseline(target: target);
    for (final v in (json['logEngage'] as List? ?? const [])) {
      b._logEngage.add((v as num).toDouble());
    }
    for (final v in (json['logRelax'] as List? ?? const [])) {
      b._logRelax.add((v as num).toDouble());
    }
    b._accepted = (json['accepted'] as num?)?.toInt() ?? b._logEngage.length;
    b._rejected = (json['rejected'] as num?)?.toInt() ?? 0;
    for (final e in EpochRejection.values) {
      final n = (json['rejections'] as Map?)?[e.id];
      if (n is num && n > 0) b._rejectionCounts[e] = n.toInt();
    }
    return b;
  }
}
