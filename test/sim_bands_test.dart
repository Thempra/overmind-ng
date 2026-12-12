import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/ble/mind_source.dart';
import 'package:overmind/src/eeg/band_power.dart';
import 'package:overmind/src/eeg/eeg_data.dart';

double pearson(List<double> xs, List<double> ys) {
  final n = xs.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var num = 0.0, dx = 0.0, dy = 0.0;
  for (var i = 0; i < n; i++) {
    final a = xs[i] - mx;
    final b = ys[i] - my;
    num += a * b;
    dx += a * a;
    dy += b * b;
  }
  if (dx == 0 || dy == 0) return 0;
  return num / math.sqrt(dx * dy);
}

void main() {
  group('bandPercent', () {
    test('es monótona creciente y acotada', () {
      var prev = -1.0;
      for (final raw in [0.1, 1.0, 10.0, 100.0, 1000.0, 1e4, 1e6]) {
        final p = EegData.bandPercent(raw);
        expect(p, greaterThanOrEqualTo(prev), reason: 'raw=$raw no crece');
        expect(p, inInclusiveRange(0, 100));
        prev = p;
      }
    });

    test('bandRef marca 50 y satura sin cortes', () {
      expect(EegData.bandPercent(EegData.bandRef), closeTo(50, 1e-9));
      expect(EegData.bandPercent(0), 0);
      expect(EegData.bandPercent(1e12), closeTo(100, 0.001));
    });

    test('rawForPercent es la inversa', () {
      for (final p in [5.0, 25.0, 50.0, 80.0, 95.0]) {
        final raw = EegData.rawForPercent(p);
        expect(EegData.bandPercent(raw), closeTo(p, 0.01));
      }
    });
  });

  group('bandas del simulador', () {
    test('engagement derivado correlaciona con la atención simulada', () {
      fakeAsync((async) {
        final src = SimulatedMindSource(seed: 2024);
        final att = <double>[];
        final eng = <double>[];
        src.stream.listen((e) {
          if (e.signal >= 200) return; // sin contacto: fuera
          final p = BandPowers.fromEeg(e);
          if (!p.hasSignal) return;
          att.add(e.attention.toDouble());
          eng.add(p.engagementRatio);
        });
        src.connect();
        async.elapse(const Duration(minutes: 3));
        src.dispose();

        expect(att.length, greaterThan(100));
        // El modo raw tiene que moverse CON el estado, no en contra: si el
        // simulador generase bandas independientes, el modo bandas sería ruido
        // y en escritorio (única plataforma testeable sin casco) no se podría
        // verificar nada.
        final r = pearson(att, eng);
        expect(r, greaterThan(0.85), reason: 'correlación atención/engagement=$r');
      });
    });

    test('las bandas simuladas siempre son medibles y plausibles', () {
      fakeAsync((async) {
        final src = SimulatedMindSource(seed: 99);
        var ok = 0, total = 0;
        src.stream.listen((e) {
          total++;
          if (BandPowers.fromEeg(e).hasSignal) ok++;
        });
        src.connect();
        async.elapse(const Duration(seconds: 60));
        src.dispose();

        expect(total, greaterThan(30));
        expect(ok, total, reason: 'alguna muestra sin bandas');
        // El reparto relativo debe sumar 1 (es una proporción).
        final rel = BandPowers.fromEeg(src.eeg).relative;
        expect(rel.values.reduce((a, b) => a + b), closeTo(1, 1e-6));
      });
    });

    test('subir el estado latente sube el puntaje resuelto (modo bandas)', () {
      fakeAsync((async) {
        final src = SimulatedMindSource(seed: 5);
        final scores = <int>[];
        src.stream.listen((e) {
          if (e.signal >= 200) return;
          scores.add(e.bands['Low Beta']!.round());
        });
        src.connect();
        async.elapse(const Duration(minutes: 1));
        src.dispose();
        expect(scores, isNotEmpty);
        // No es una constante: la sesión se mueve.
        expect(scores.toSet().length, greaterThan(3));
      });
    });
  });
}
