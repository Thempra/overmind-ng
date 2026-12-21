import 'band_power.dart';
import 'eeg_data.dart';
import 'power_mode.dart';
import 'signal_quality.dart';

/// Par de valores 0-100 listo para consumir por el juego, con su procedencia.
///
/// Los consumidores (duelo, globo, balancín, analizador) siguen leyendo
/// `attention`/`meditation` en la misma escala de siempre: lo único que cambia
/// es **de dónde salen**. Así el modo es transversal a todas las plataformas y
/// no hay dos lógicas de juego que mantener.
class EegPower {
  const EegPower({
    required this.attention,
    required this.meditation,
    required this.mode,
    this.calibrating = false,
    this.baselineSamples = 0,
    this.baselineTarget = BandBaseline.defaultTarget,
    this.unavailable = false,
    this.confidence,
    this.rejectedEpochs = 0,
    this.offeredEpochs = 0,
  });

  final double attention;
  final double meditation;
  final EegPowerMode mode;

  /// En modo [EegPowerMode.bands] y sin línea base todavía: los valores son
  /// neutros (50) y el HUD debe decirlo. En eSense siempre es `false`.
  final bool calibrating;

  final int baselineSamples;
  final int baselineTarget;

  /// No hay lectura válida (sin contacto o sin paquete `0x83`).
  final bool unavailable;

  /// 0..1 confidence of the scores (from the bootstrap CI of the baseline),
  /// null in eSense mode or while calibrating. Never a silent 50/50: when
  /// [calibrating] the HUD shows CAL, and when [confidence] is low the value
  /// is still shown but flagged.
  final double? confidence;

  /// Epochs rejected by [BandBaseline] screening in this calibration.
  final int rejectedEpochs;

  /// Epochs offered to the baseline so far (`accepted + rejected`).
  final int offeredEpochs;

  static const zeros = EegPower(
    attention: 0,
    meditation: 0,
    mode: EegPowerMode.esense,
    unavailable: true,
  );

  @override
  String toString() => 'EegPower(att=${attention.toStringAsFixed(1)}, '
      'med=${meditation.toStringAsFixed(1)}, ${mode.id}'
      '${calibrating ? ', calibrando' : ''})';
}

/// Resuelve un [EegData] al par 0-100. Inyectable en los juegos para que no
/// dependan de `provider` ni de un controlador concreto.
typedef PowerProbe = EegPower Function(EegData? eeg);

/// Probe por defecto: eSense tal cual (comportamiento histórico, sin calibración).
EegPower esensePowerProbe(EegData? eeg) {
  if (eeg == null) return EegPower.zeros;
  return EegPower(
    attention: eeg.attention.toDouble(),
    meditation: eeg.meditation.toDouble(),
    mode: EegPowerMode.esense,
    unavailable: !eeg.hasData,
  );
}

/// Traduce un [EegData] al par 0-100 que consume el juego, según el modo.
class EegPowerResolver {
  EegPowerResolver({
    required this.baseline,
    EegPowerMode mode = EegPowerMode.esense,
  }) : _mode = mode;

  BandBaseline baseline;
  EegPowerMode _mode;

  EegPowerMode get mode => _mode;

  set mode(EegPowerMode value) => _mode = value;

  /// La línea base solo se alimenta en modo bands y con contacto válido.
  void recalibrate() => baseline.reset();

  /// [learn] permite consultar el valor sin alimentar la línea base (la UI
  /// repinta muchas veces con la misma muestra).
  EegPower resolve(EegData eeg, {bool learn = true}) {
    if (_mode == EegPowerMode.esense) {
      return EegPower(
        attention: eeg.attention.toDouble().clamp(0, 100).toDouble(),
        meditation: eeg.meditation.toDouble().clamp(0, 100).toDouble(),
        mode: EegPowerMode.esense,
        unavailable: !eeg.hasData,
      );
    }

    final bands = BandPowers.fromEeg(eeg);
    final usable = eeg.hasData &&
        eeg.signalQuality != SignalQuality.offline &&
        eeg.signalQuality != SignalQuality.unknown &&
        bands.hasSignal;

    if (!usable) {
      return EegPower(
        attention: 0,
        meditation: 0,
        mode: EegPowerMode.bands,
        calibrating: !baseline.isReady,
        baselineSamples: baseline.samples,
        baselineTarget: baseline.target,
        unavailable: true,
      );
    }

    if (learn) baseline.add(bands, poorSignal: eeg.signal);

    if (!baseline.isReady) {
      // Sin referencia no se inventan números: neutro y a la vista.
      return EegPower(
        attention: 50,
        meditation: 50,
        mode: EegPowerMode.bands,
        calibrating: true,
        baselineSamples: baseline.samples,
        baselineTarget: baseline.target,
        rejectedEpochs: baseline.rejected,
        offeredEpochs: baseline.offered,
      );
    }

    return EegPower(
      attention: (baseline.scoreEngagement(bands) ?? 50).clamp(0, 100).toDouble(),
      meditation: (baseline.scoreRelax(bands) ?? 50).clamp(0, 100).toDouble(),
      mode: EegPowerMode.bands,
      baselineSamples: baseline.samples,
      baselineTarget: baseline.target,
      confidence: baseline.confidence,
      rejectedEpochs: baseline.rejected,
      offeredEpochs: baseline.offered,
    );
  }
}
