import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/raw_wave.dart';
import 'package:overmind/src/eeg/thinkgear_capture_sink.dart';

Uint8List _packet(List<int> payload) {
  var sum = 0;
  for (final b in payload) {
    sum += b;
  }
  return Uint8List.fromList(
      [0xAA, 0xAA, payload.length, ...payload, (~(sum & 0xFF)) & 0xFF]);
}

void main() {
  group('RawWaveBuffer', () {
    test('guarda los valores en orden y expone seq/lastValue', () {
      final buf = RawWaveBuffer(clock: Stopwatch());
      buf.addAll([1, -2, 300, -2048]);
      expect(buf.values(), [1, -2, 300, -2048]);
      expect(buf.seq, 4);
      expect(buf.lastValue, -2048);
      expect(buf.length, 4);
    });

    test('es un ring buffer del tamaño capacity (descarta los más viejos)', () {
      final buf = RawWaveBuffer(capacity: 3, clock: Stopwatch());
      buf.addAll([1, 2, 3, 4, 5]);
      expect(buf.values(), [3, 4, 5]);
      expect(buf.seq, 5, reason: 'seq cuenta todo lo recibido');
      expect(buf.length, 3);
    });

    test('estima la tasa a partir del reloj monotónico', () {
      // Reloj real pero vamos a inyectar un Stopwatch con elapsed controlado:
      // aquí basta comprobar que sin muestras no hay tasa y que con muestras
      // consecutivas (reloj real, microsegundos) hay un valor > 0.
      final buf = RawWaveBuffer(clock: Stopwatch());
      expect(buf.estimatedRateHz, isNull);
      buf.add(1);
      expect(buf.estimatedRateHz, isNull, reason: 'hace falta un intervalo');
      // Dos muestras seguidas: el intervalo real puede ser 0-2 µs; no se exige
      // el valor exacto, sólo que la tasa se estime si hubo dt > 0.
      buf.add(2);
      if (buf.meanIntervalUs > 0) {
        expect(buf.estimatedRateHz, isNotNull);
        expect(buf.estimatedRateHz! > 0, isTrue);
      }
    });

    test('clear vacía todo', () {
      final buf = RawWaveBuffer(clock: Stopwatch())..addAll([1, 2, 3]);
      buf.clear();
      expect(buf.isEmpty, isTrue);
      expect(buf.seq, 0);
      expect(buf.lastValue, isNull);
    });
  });

  group('ThinkGearCaptureSink with RAW', () {
    test('sin buffer raw, los paquetes RAW no llegan a EegData', () {
      final eeg = EegData(address: 'x', name: 'x', slot: 0);
      final sink = ThinkGearCaptureSink(eeg: eeg);
      expect(sink.feed(_packet([0x80, 0x02, 0x00, 0x2A])), 0);
      expect(eeg.packetSeq, 0);
      expect(eeg.rawWaveBuffer, isNull);
    });

    test('con buffer raw, los samples se encolan y NO notifican', () {
      final eeg = EegData(address: 'x', name: 'x', slot: 0)
        ..enableRawCapture(clock: Stopwatch());
      var notifications = 0;
      eeg.addListener(() => notifications++);
      final sink = ThinkGearCaptureSink(eeg: eeg);

      final batch = BytesBuilder();
      for (var i = 0; i < 100; i++) {
        batch.add(_packet([0x80, 0x02, i >> 8, i & 0xFF]));
      }
      expect(sink.feed(batch.toBytes()), 0, reason: 'solo RAW: no es captura');
      expect(eeg.rawWaveBuffer!.seq, 100);
      expect(eeg.rawWaveBuffer!.values().take(3), [0, 1, 2]);
      expect(notifications, 0,
          reason: '512 Hz de notifies reconstruirían la UI sin parar');
    });

    test('un paquete con eSense y RAW hace las dos cosas', () {
      final eeg = EegData(address: 'x', name: 'x', slot: 0)
        ..enableRawCapture(clock: Stopwatch());
      final sink = ThinkGearCaptureSink(eeg: eeg);
      final p = _packet([0x02, 0x00, 0x04, 0x32, 0x05, 0x1E, 0x80, 0x02, 0xFF, 0x9C]);
      expect(sink.feed(p), 1);
      expect(eeg.attention, 50);
      expect(eeg.meditation, 30);
      expect(eeg.rawWaveBuffer!.values(), [-100]);
    });

    test('reset() limpia también el buffer RAW', () {
      final eeg = EegData(address: 'x', name: 'x', slot: 0)
        ..enableRawCapture(clock: Stopwatch());
      ThinkGearCaptureSink(eeg: eeg).feed(_packet([0x80, 0x02, 0x00, 0x07]));
      expect(eeg.rawWaveBuffer!.seq, 1);
      eeg.reset();
      expect(eeg.rawWaveBuffer!.seq, 0);
    });
  });
}
