import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/band_power.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/power_mode.dart';
import 'package:overmind/src/state/power_mode_controller.dart';
import 'package:overmind/src/state/settings_store.dart';

EegData eegWith({int attention = 60, double lowBeta = 400}) {
  final e = EegData(address: 'a', name: 'a', slot: 1);
  e.applyCapture(
    signal: 0,
    attention: attention,
    meditation: 40,
    rawDelta: 1000,
    rawTheta: 500,
    rawLowAlpha: 300,
    rawHighAlpha: 200,
    rawLowBeta: lowBeta,
    rawHighBeta: 200,
    rawLowGamma: 100,
    rawHighGamma: 50,
  );
  return e;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('overmind_settings_');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  SettingsStore storeIn(Directory dir) =>
      SettingsStore(dirProvider: () async => dir);

  group('SettingsStore', () {
    test('sin fichero devuelve vacío y null', () async {
      final s = storeIn(tmp);
      expect(await s.readAll(), isEmpty);
      expect(await s.get('x'), isNull);
    });

    test('escribe y lee claves sueltas', () async {
      final s = storeIn(tmp);
      await s.set('a', 1);
      await s.set('b', 'dos');
      expect(await s.get('a'), 1);
      expect(await s.get('b'), 'dos');
    });

    test('escribir una clave NO borra las demás', () async {
      final s = storeIn(tmp);
      await s.set('locale', 'en');
      await s.set('powerMode', 'bands');
      expect(await s.get('locale'), 'en');
      expect(await s.get('powerMode'), 'bands');
    });

    test('remove elimina solo su clave', () async {
      final s = storeIn(tmp);
      await s.set('locale', 'en');
      await s.set('powerBaseline', {'x': 1});
      await s.remove('powerBaseline');
      expect(await s.get('powerBaseline'), isNull);
      expect(await s.get('locale'), 'en');
    });

    test('fichero corrupto se ignora sin lanzar', () async {
      final f = File('${tmp.path}/${SettingsStore.defaultFileName}');
      await f.writeAsString('{esto no es json');
      final s = storeIn(tmp);
      expect(await s.readAll(), isEmpty);
      expect(await s.get('locale'), isNull);
    });

    test('json raíz que no es objeto también se ignora', () async {
      final f = File('${tmp.path}/${SettingsStore.defaultFileName}');
      await f.writeAsString('[1,2,3]');
      final s = storeIn(tmp);
      expect(await s.readAll(), isEmpty);
    });

    test('el fichero en disco es JSON legible con todas las claves', () async {
      final s = storeIn(tmp);
      await s.set('locale', 'es');
      await s.set('powerMode', 'bands');
      final raw = await File(
        '${tmp.path}/${SettingsStore.defaultFileName}',
      ).readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      expect(map['locale'], 'es');
      expect(map['powerMode'], 'bands');
    });
  });

  group('PowerModeController', () {
    test('por defecto: eSense (comportamiento histórico)', () {
      final c = PowerModeController(store: storeIn(tmp));
      expect(c.mode, EegPowerMode.esense);
      expect(c.resolve(eegWith(attention: 77)).attention, 77);
    });

    test('setMode persiste y sobrevive a un controlador nuevo', () async {
      final store = storeIn(tmp);
      final c = PowerModeController(store: store);
      await c.setMode(EegPowerMode.bands);
      expect(c.mode, EegPowerMode.bands);

      final c2 = PowerModeController(store: storeIn(tmp));
      await c2.load();
      expect(c2.mode, EegPowerMode.bands);
      expect(c2.loaded, isTrue);
    });

    test('no borra el idioma al guardar el modo', () async {
      final store = storeIn(tmp);
      await store.set('locale', 'en');
      final c = PowerModeController(store: store);
      await c.setMode(EegPowerMode.bands);
      expect(await store.get('locale'), 'en');
      expect(await store.get('powerMode'), 'bands');
    });

    test('cambiar a bands invalida la calibración previa', () async {
      final c = PowerModeController(
        store: storeIn(tmp),
        baseline: BandBaseline(target: 2),
      );
      await c.setMode(EegPowerMode.bands);
      c.resolve(eegWith());
      c.resolve(eegWith());
      expect(c.baseline.isReady, isTrue);
      await c.setMode(EegPowerMode.esense);
      await c.setMode(EegPowerMode.bands);
      expect(c.baseline.isReady, isFalse);
    });

    test('al completar la línea base la persiste en settings.json', () async {
      final store = storeIn(tmp);
      final c = PowerModeController(
        store: store,
        baseline: BandBaseline(target: 3),
        mode: EegPowerMode.bands,
      );
      for (var i = 0; i < 3; i++) {
        c.resolve(eegWith());
      }
      // El guardado es fire-and-forget; se espera un turno del event loop.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final saved = await store.get(PowerModeController.baselineKey);
      expect(saved, isA<Map>());
      expect((saved as Map)['samples'], 3);
    });

    test('recalibrate vacía la línea base y la borra del disco', () async {
      final store = storeIn(tmp);
      final c = PowerModeController(
        store: store,
        baseline: BandBaseline(target: 2),
        mode: EegPowerMode.bands,
      );
      c.resolve(eegWith());
      c.resolve(eegWith());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await store.get(PowerModeController.baselineKey), isNotNull);

      await c.recalibrate();
      expect(c.baseline.isReady, isFalse);
      expect(await store.get(PowerModeController.baselineKey), isNull);
    });

    test('notifica a los listeners al cambiar de modo', () async {
      final c = PowerModeController(store: storeIn(tmp));
      var notifications = 0;
      c.addListener(() => notifications++);
      await c.setMode(EegPowerMode.bands);
      expect(notifications, greaterThan(0));
    });

    test('settings.json corrupto no rompe load()', () async {
      await File('${tmp.path}/${SettingsStore.defaultFileName}')
          .writeAsString('no-json');
      final c = PowerModeController(store: storeIn(tmp));
      await c.load();
      expect(c.mode, EegPowerMode.esense);
      expect(c.loaded, isTrue);
    });
  });
}
