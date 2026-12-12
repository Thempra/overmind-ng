import 'dart:math' as math;

import 'eeg_data.dart';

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

/// Línea base adaptativa de los ratios de banda, por sesión.
///
/// Acumula las primeras [target] muestras válidas y calcula mediana y MAD de
/// `log(ratio)`. Después **se congela**: si siguiera adaptándose, el jugador
/// podría entrenar el umbral moviendo la cabeza.
///
/// Mediana y MAD, no media y desviación típica: un parpadeo mete picos de 10×
/// en delta y con media la línea base queda inservible en dos parpadeos.
class BandBaseline {
  BandBaseline({this.target = defaultTarget});

  static const defaultTarget = 20;

  /// Desviación mínima en unidades logarítmicas. Sin este suelo, un MAD de 0
  /// (muestras idénticas, típico en simulación) haría explotar el z-score.
  static const minSpreadLog = 0.25;

  /// Ganancia de la sigmoide: con `k≈1.4` una caída del 50 % en el ratio
  /// (log ≈ −0.69) lleva el puntaje a ~6/100, y doblarlo lo lleva a ~88.
  static const gain = 1.4;

  final int target;

  final List<double> _logEngage = [];
  final List<double> _logRelax = [];

  bool get isReady => _logEngage.length >= target;
  int get samples => _logEngage.length;
  int get remaining => math.max(0, target - _logEngage.length);

  void reset() {
    _logEngage.clear();
    _logRelax.clear();
  }

  /// Añade una muestra. Ignora las que no tienen señal (sin contacto), para no
  /// contaminar la línea base con ceros.
  void add(BandPowers p) {
    if (isReady) return;
    if (!p.hasSignal) return;
    final e = p.engagementRatio;
    final r = p.relaxRatio;
    if (e <= 0 || r <= 0) return;
    _logEngage.add(math.log(e));
    _logRelax.add(math.log(r));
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
    return b;
  }
}
