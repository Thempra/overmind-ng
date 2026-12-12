import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/signal_quality.dart';
import 'package:overmind/src/eeg/thinkgear_capture_sink.dart';

/// Paquete ThinkGear válido: `[0xAA, 0xAA, PLENGTH, payload, ~suma]`.
Uint8List packet(List<int> payload) {
  var sum = 0;
  for (final b in payload) {
    sum += b;
  }
  return Uint8List.fromList([
    0xAA,
    0xAA,
    payload.length,
    ...payload,
    (~(sum & 0xFF)) & 0xFF,
  ]);
}

/// Paquete con eSense (atención/meditación) y sin bandas.
Uint8List esensePacket({int attention = 50, int meditation = 50}) => packet([
  0x02, 0x00, // poor signal = 0
  0x04, attention,
  0x05, meditation,
]);

void main() {
  late EegData eeg;
  late ThinkGearCaptureSink sink;

  setUp(() {
    eeg = EegData(address: 'x', name: 'x', slot: 1);
    sink = ThinkGearCaptureSink(eeg: eeg);
  });

  group('ThinkGearCaptureSink', () {
    test('aplica capturas de paquetes consecutivos (no se queda en la 1ª)', () {
      // El bug original de NeuroSkyBle ponía un flag y descartaba todo lo que
      // llegaba después de la primera captura. Aquí se comprueba el flujo.
      expect(sink.feed(esensePacket(attention: 11)), 1);
      expect(eeg.attention, 11);

      expect(sink.feed(esensePacket(attention: 22)), 1);
      expect(eeg.attention, 22);

      expect(sink.feed(esensePacket(attention: 33)), 1);
      expect(eeg.attention, 33);
    });

    test('aplica varias capturas dentro de un mismo notify BLE', () {
      final batch = Uint8List.fromList([
        ...esensePacket(attention: 40),
        ...esensePacket(attention: 60),
        ...esensePacket(attention: 80),
      ]);

      expect(sink.feed(batch), 3);
      // Gana la última del lote, en orden.
      expect(eeg.attention, 80);
      expect(eeg.packetSeq, 3);
    });

    test('un notify partido en trozos se reensambla entre llamadas', () {
      final bytes = esensePacket(attention: 77);
      const cut = 4;

      expect(sink.feed(bytes.sublist(0, cut)), 0, reason: 'aún incompleto');
      expect(eeg.packetSeq, 0);

      expect(sink.feed(bytes.sublist(cut)), 1);
      expect(eeg.attention, 77);
      expect(eeg.packetSeq, 1);
    });

    test('checksum corrupto no aplica captura ni avanza el contador', () {
      final bad = esensePacket(attention: 99)..[6] = 0x00;
      expect(sink.feed(bad), 0);
      expect(eeg.packetSeq, 0);
    });

    test('lote vacío no rompe ni aplica nada', () {
      expect(sink.feed(const <int>[]), 0);
      expect(eeg.packetSeq, 0);
    });

    test('poorSignal=200 no se confunde con ausencia de paquetes', () {
      final noContact = packet([0x02, 200, 0x04, 0x00, 0x05, 0x00]);
      expect(sink.feed(noContact), 1);
      // El paquete se contó (enlace vivo) aunque no haya contacto.
      expect(eeg.packetSeq, 1);
      expect(eeg.signal, 200);
      expect(eeg.signalQuality, SignalQuality.offline);
    });
  });
}
