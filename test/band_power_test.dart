import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/band_power.dart';

BandPowers bands({
  double delta = 1000,
  double theta = 500,
  double lowAlpha = 300,
  double highAlpha = 200,
  double lowBeta = 400,
  double highBeta = 200,
  double lowGamma = 100,
  double highGamma = 50,
}) =>
    BandPowers(
      delta: delta,
      theta: theta,
      lowAlpha: lowAlpha,
      highAlpha: highAlpha,
      lowBeta: lowBeta,
      highBeta: highBeta,
      lowGamma: lowGamma,
      highGamma: highGamma,
    );

void main() {
  group('BandPowers', () {
    test('total suma las cinco bandas agregadas', () {
      final p = bands();
      expect(p.total, 1000 + 500 + 500 + 600 + 150);
      expect(p.alpha, 500);
      expect(p.beta, 600);
      expect(p.gamma, 150);
    });

    test('las potencias relativas suman 1', () {
      final r = bands().relative;
      expect(r.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
    });

    test('sin señal: total 0, relative vacío, ratios 0', () {
      final p = BandPowers.empty;
      expect(p.hasSignal, isFalse);
      expect(p.relative, isEmpty);
      expect(p.engagementRatio, 0);
      expect(p.relaxRatio, 0);
      expect(p.total, 0);
    });

    test('engagement = beta / (alpha + theta)', () {
      // beta 600, alpha+theta 1000 → 0.6
      expect(bands().engagementRatio, closeTo(0.6, 1e-9));
    });

    test('relax = (alpha + theta) / beta', () {
      expect(bands().relaxRatio, closeTo(1000 / 600, 1e-9));
    });

    test('los ratios son invariantes a escala (no dependen de la ganancia)', () {
      final a = bands();
      final b = bands(
        delta: a.delta * 7,
        theta: a.theta * 7,
        lowAlpha: a.lowAlpha * 7,
        highAlpha: a.highAlpha * 7,
        lowBeta: a.lowBeta * 7,
        highBeta: a.highBeta * 7,
        lowGamma: a.lowGamma * 7,
        highGamma: a.highGamma * 7,
      );
      expect(b.engagementRatio, closeTo(a.engagementRatio, 1e-9));
      expect(b.relaxRatio, closeTo(a.relaxRatio, 1e-9));
    });

    test('división por cero no explota', () {
      final p = bands(
        theta: 0,
        lowAlpha: 0,
        highAlpha: 0,
        lowBeta: 0,
        highBeta: 0,
      );
      expect(p.engagementRatio, 0);
      expect(p.relaxRatio, 0);
    });
  });

  group('BandBaseline', () {
    test('no está lista antes de target muestras', () {
      final b = BandBaseline();
      for (var i = 0; i < BandBaseline.defaultTarget - 1; i++) {
        b.add(bands());
      }
      expect(b.isReady, isFalse);
      expect(b.remaining, 1);
      b.add(bands());
      expect(b.isReady, isTrue);
      expect(b.remaining, 0);
    });

    test('la mediana aguanta un outlier de 10x (parpadeo)', () {
      // Un pico en delta (parpadeo) ya no entra en la línea base: lo descarta
      // el cribado de época, y aun así la mediana aguanta un pico en beta.
      final b = BandBaseline(target: 5);
      for (var i = 0; i < 4; i++) {
        b.add(bands());
      }
      b.add(bands(delta: 100000)); // artefacto: rechazado
      expect(b.rejected, 1);
      expect(b.isReady, isFalse);
      expect(b.lastRejection, EpochRejection.artefact);
      // El ratio de engagement no depende de delta, así que se usa un pico en
      // beta: 4 muestras normales + 1 con beta x10.
      final b2 = BandBaseline(target: 5);
      for (var i = 0; i < 4; i++) {
        b2.add(bands());
      }
      b2.add(bands(lowBeta: 4000, highBeta: 2000));
      final score = b2.scoreEngagement(bands());
      // Con mediana la muestra normal puntúa cerca del centro, no en el suelo.
      expect(score, isNotNull);
      expect(score!, greaterThan(30));
    });

    test('congela la línea base al llegar a target', () {
      final b = BandBaseline(target: 3);
      for (var i = 0; i < 3; i++) {
        b.add(bands());
      }
      expect(b.isReady, isTrue);
      final before = b.scoreEngagement(bands());
      // Muestras posteriores no alteran la referencia.
      for (var i = 0; i < 50; i++) {
        b.add(bands(lowBeta: 9000, highBeta: 9000));
      }
      expect(b.scoreEngagement(bands()), closeTo(before!, 1e-9));
      expect(b.samples, 3);
    });

    test('z = 0 → 50 (la muestra media puntúa neutro)', () {
      final b = BandBaseline(target: 3);
      for (var i = 0; i < 3; i++) {
        b.add(bands());
      }
      expect(b.scoreEngagement(bands()), closeTo(50, 1e-6));
      expect(b.scoreRelax(bands()), closeTo(50, 1e-6));
    });

    test('más engagement sube el puntaje, menos lo baja', () {
      final b = BandBaseline(target: 3);
      for (var i = 0; i < 3; i++) {
        b.add(bands());
      }
      final low = b.scoreEngagement(bands(lowBeta: 200, highBeta: 100))!;
      final mid = b.scoreEngagement(bands())!;
      final high = b.scoreEngagement(bands(lowBeta: 800, highBeta: 400))!;
      expect(low, lessThan(mid));
      expect(mid, lessThan(high));
      expect(low, greaterThanOrEqualTo(0));
      expect(high, lessThanOrEqualTo(100));
    });

    test('el puntaje queda dentro de 0-100 incluso con ratios extremos', () {
      final b = BandBaseline(target: 3);
      for (var i = 0; i < 3; i++) {
        b.add(bands());
      }
      expect(b.scoreEngagement(bands(lowBeta: 1e9, highBeta: 1e9))!, lessThanOrEqualTo(100));
      expect(b.scoreEngagement(bands(lowBeta: 0.0001, highBeta: 0.0001))!, greaterThanOrEqualTo(0));
    });

    test('sin muestras no puntúa (null), no inventa 0', () {
      final b = BandBaseline();
      expect(b.scoreEngagement(bands()), isNull);
      expect(b.scoreRelax(bands()), isNull);
    });

    test('ignora muestras sin señal (sin contacto)', () {
      final b = BandBaseline(target: 3);
      b.add(BandPowers.empty);
      b.add(BandPowers.empty);
      expect(b.samples, 0);
      expect(b.isReady, isFalse);
    });

    test('reset vuelve a calibrar', () {
      final b = BandBaseline(target: 2);
      b.add(bands());
      b.add(bands());
      expect(b.isReady, isTrue);
      b.reset();
      expect(b.isReady, isFalse);
      expect(b.samples, 0);
      expect(b.scoreEngagement(bands()), isNull);
    });

    test('serializa y restaura la línea base', () {
      final b = BandBaseline(target: 4);
      for (var i = 0; i < 4; i++) {
        b.add(bands());
      }
      final restored = BandBaseline.fromJson(b.toJson());
      expect(restored.isReady, isTrue);
      expect(restored.samples, 4);
      expect(
        restored.scoreEngagement(bands(lowBeta: 900, highBeta: 400)),
        closeTo(b.scoreEngagement(bands(lowBeta: 900, highBeta: 400))!, 1e-9),
      );
    });

    test('un MAD de cero no produce NaN', () {
      final b = BandBaseline(target: 3);
      for (var i = 0; i < 3; i++) {
        b.add(bands());
      }
      final s = b.scoreEngagement(bands())!;
      expect(s.isNaN, isFalse);
      expect(s.isInfinite, isFalse);
    });
  });
}

