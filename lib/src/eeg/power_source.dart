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

  EegPower resolve(EegData eeg) {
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

    baseline.add(bands);

    if (!baseline.isReady) {
      // Sin referencia no se inventan números: neutro y a la vista.
      return EegPower(
        attention: 50,
        meditation: 50,
        mode: EegPowerMode.bands,
        calibrating: true,
        baselineSamples: baseline.samples,
        baselineTarget: baseline.target,
      );
    }

    return EegPower(
      attention: (baseline.scoreEngagement(bands) ?? 50).clamp(0, 100).toDouble(),
      meditation: (baseline.scoreRelax(bands) ?? 50).clamp(0, 100).toDouble(),
      mode: EegPowerMode.bands,
      baselineSamples: baseline.samples,
      baselineTarget: baseline.target,
    );
  }
}
