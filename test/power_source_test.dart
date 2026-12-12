import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/band_power.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/power_mode.dart';
import 'package:overmind/src/eeg/power_source.dart';

EegData eegWith({
  int attention = 72,
  int meditation = 40,
  int signal = 0,
  double delta = 1000,
  double theta = 500,
  double lowAlpha = 300,
  double highAlpha = 200,
  double lowBeta = 400,
  double highBeta = 200,
}) {
  final e = EegData(address: 'a', name: 'a', slot: 1);
  e.applyCapture(
    signal: signal,
    attention: attention,
    meditation: meditation,
    rawDelta: delta,
    rawTheta: theta,
    rawLowAlpha: lowAlpha,
    rawHighAlpha: highAlpha,
    rawLowBeta: lowBeta,
    rawHighBeta: highBeta,
    rawLowGamma: 100,
    rawHighGamma: 50,
  );
  return e;
}

void main() {
  group('EegPowerMode', () {
    test('ids estables', () {
      expect(EegPowerMode.esense.id, 'esense');
      expect(EegPowerMode.bands.id, 'bands');
    });

    test('fromId cae en esense ante cualquier basura', () {
      expect(EegPowerMode.fromId('bands'), EegPowerMode.bands);
      expect(EegPowerMode.fromId('esense'), EegPowerMode.esense);
      expect(EegPowerMode.fromId(null), EegPowerMode.esense);
      expect(EegPowerMode.fromId('BANDS'), EegPowerMode.esense);
    });
  });

  group('EegPowerResolver · modo eSense', () {
    test('devuelve exactamente attention/meditation', () {
      final r = EegPowerResolver(baseline: BandBaseline());
      final p = r.resolve(eegWith(attention: 72, meditation: 40));
      expect(p.attention, 72);
      expect(p.meditation, 40);
      expect(p.mode, EegPowerMode.esense);
      expect(p.calibrating, isFalse);
      expect(p.unavailable, isFalse);
    });

    test('sin paquetes marca unavailable', () {
      final e = EegData(address: 'a', name: 'a', slot: 1);
      final r = EegPowerResolver(baseline: BandBaseline());
      expect(r.resolve(e).unavailable, isTrue);
    });

    test('sin contacto devuelve ceros', () {
      final r = EegPowerResolver(baseline: BandBaseline());
      final p = r.resolve(eegWith(signal: 200));
      expect(p.attention, 0);
      expect(p.meditation, 0);
    });
  });

  group('EegPowerResolver · modo bandas', () {
    test('mientras calibra devuelve 50 y lo dice', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 5),
        mode: EegPowerMode.bands,
      );
      final p = r.resolve(eegWith());
      expect(p.attention, 50);
      expect(p.meditation, 50);
      expect(p.calibrating, isTrue);
      expect(p.baselineSamples, 1);
      expect(p.baselineTarget, 5);
    });

    test('tras calibrar puntúa y deja de estar calibrating', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 3),
        mode: EegPowerMode.bands,
      );
      for (var i = 0; i < 3; i++) {
        r.resolve(eegWith());
      }
      final p = r.resolve(eegWith());
      expect(p.calibrating, isFalse);
      expect(p.attention, closeTo(50, 1e-6));
    });

    test('sin contacto: ceros, no toca la línea base', () {
      final baseline = BandBaseline(target: 3);
      final r = EegPowerResolver(baseline: baseline, mode: EegPowerMode.bands);
      final p = r.resolve(eegWith(signal: 200));
      expect(p.unavailable, isTrue);
      expect(p.attention, 0);
      expect(p.meditation, 0);
      expect(baseline.samples, 0);
    });

    test('sin bandas (solo eSense en el paquete): unavailable', () {
      final e = EegData(address: 'a', name: 'a', slot: 1);
      e.applyCapture(
        signal: 0,
        attention: 50,
        meditation: 50,
        rawDelta: 0,
        rawTheta: 0,
        rawLowAlpha: 0,
        rawHighAlpha: 0,
        rawLowBeta: 0,
        rawHighBeta: 0,
        rawLowGamma: 0,
        rawHighGamma: 0,
      );
      final r = EegPowerResolver(baseline: BandBaseline(), mode: EegPowerMode.bands);
      expect(r.resolve(e).unavailable, isTrue);
    });

    test('más beta sube el engagement respecto a la línea base', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 3),
        mode: EegPowerMode.bands,
      );
      for (var i = 0; i < 3; i++) {
        r.resolve(eegWith());
      }
      final low = r.resolve(eegWith(lowBeta: 200, highBeta: 100)).attention;
      final mid = r.resolve(eegWith()).attention;
      final high = r.resolve(eegWith(lowBeta: 1200, highBeta: 600)).attention;
      expect(low, lessThan(mid));
      expect(mid, lessThan(high));
    });

    test('cambiar de modo no arrastra la calibración', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 2),
        mode: EegPowerMode.bands,
      );
      r.resolve(eegWith());
      r.resolve(eegWith());
      r.mode = EegPowerMode.esense;
      expect(r.resolve(eegWith(attention: 88)).attention, 88);
      r.recalibrate();
      r.mode = EegPowerMode.bands;
      expect(r.baseline.isReady, isFalse);
    });
  });
}
