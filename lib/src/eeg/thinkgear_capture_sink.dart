import 'dart:typed_data';

import 'eeg_data.dart';
import 'thinkgear_parser.dart';

/// Puente único entre el parser ThinkGear y un [EegData].
///
/// Antes cada fuente (BLE y SPP) repetía el mismo bloque de `applyCapture` con
/// sus 12 argumentos, y la versión BLE además descartaba todo salvo la primera
/// captura. Centralizarlo aquí hace que las dos rutas de transporte se
/// comporten igual y permite probar el flujo continuo de frames **sin** un
/// dispositivo BLE (el parser es Dart puro).
class ThinkGearCaptureSink {
  ThinkGearCaptureSink({required this.eeg, ThinkGearParser? parser})
      : _parser = parser ?? ThinkGearParser();

  final EegData eeg;
  final ThinkGearParser _parser;

  /// Alimenta bytes y aplica **todas** las capturas completas del lote.
  ///
  /// Devuelve cuántas capturas válidas se aplicaron (0 si el lote solo tenía
  /// fragmentos o checksums malos). Nunca descarta las capturas posteriores de
  /// un mismo `notify`: un `notify` BLE puede traer varios frames.
  ///
  /// RAW_WAVE (`0x80`) packets are ~512 per second: when [eeg] has a raw
  /// buffer enabled they are pushed into it and **do not** call
  /// `notifyListeners`, so the UI is not rebuilt 512 times a second.
  int feed(List<int> bytes) {
    if (bytes.isEmpty) return 0;
    final captures = _parser.addBytes(Uint8List.fromList(bytes));
    var applied = 0;
    for (final c in captures) {
      if (c.rawSamples.isNotEmpty && eeg.rawWaveBuffer != null) {
        eeg.addRawSamples(c.rawSamples);
      }
      if (!c.hasFrameData) {
        // RAW-only packet: nothing for the frame model to update, so it is not
        // counted as an applied capture (the stream must not fire at 512 Hz).
        continue;
      }
      eeg.applyCapture(
        signal: c.poorSignal,
        attention: c.attention,
        meditation: c.meditation,
        rawDelta: c.rawDelta.toDouble(),
        rawTheta: c.rawTheta.toDouble(),
        rawLowAlpha: c.rawLowAlpha.toDouble(),
        rawHighAlpha: c.rawHighAlpha.toDouble(),
        rawLowBeta: c.rawLowBeta.toDouble(),
        rawHighBeta: c.rawHighBeta.toDouble(),
        rawLowGamma: c.rawLowGamma.toDouble(),
        rawHighGamma: c.rawHighGamma.toDouble(),
        blinkStrength: c.blinkStrength,
        blinkDetected: c.blinkDetected,
      );
      applied++;
    }
    return applied;
  }
}
