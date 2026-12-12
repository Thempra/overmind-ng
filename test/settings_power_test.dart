import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/power_mode.dart';
import 'package:overmind/src/i18n/l10n.dart';
import 'package:overmind/src/screens/settings_screen.dart';
import 'package:overmind/src/state/eeg_store.dart';
import 'package:overmind/src/state/power_mode_controller.dart';
import 'package:overmind/src/state/settings_store.dart';
import 'package:overmind/src/theme.dart';
import 'package:provider/provider.dart';

/// Los `testWidgets` corren en un zone de tiempo falso: cualquier I/O real
/// (crear el directorio, leer settings.json) tiene que ir dentro de
/// `tester.runAsync`, o el await nunca se completa y el test se cuelga.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('overmind_settings_ui_');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<(PowerModeController, SettingsStore, LocaleController)> boot(
    WidgetTester tester, {
    EegPowerMode mode = EegPowerMode.esense,
  }) async {
    late PowerModeController power;
    late SettingsStore store;
    late LocaleController locale;
    await tester.runAsync(() async {
      store = SettingsStore(dirProvider: () async => tmp);
      // Sin esto el idioma sale del sistema (inglés en el runner de tests).
      locale = LocaleController(
        store: LocaleSettingsStore(dirProvider: () async => tmp),
        systemLanguageCode: 'es',
      );
      await locale.load();
      power = PowerModeController(store: store, mode: mode);
    });
    return (power, store, locale);
  }

  Future<void> pumpSettings(
    WidgetTester tester, {
    required PowerModeController power,
    required LocaleController locale,
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => EegStore()),
          ChangeNotifierProvider.value(value: locale),
          ChangeNotifierProvider.value(value: power),
        ],
        child: MaterialApp(
          theme: overmindTheme(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('la sección de fuente de señal existe y arranca en eSense',
      (tester) async {
    final (power, _, locale) = await boot(tester);
    await pumpSettings(tester, power: power, locale: locale);

    expect(find.text('Fuente de señal'), findsOneWidget);
    expect(find.text('eSense (NeuroSky)'), findsOneWidget);
    expect(find.text('Bandas crudas'), findsOneWidget);
    // En eSense no hay calibración que mostrar.
    expect(find.text('Recalibrar'), findsNothing);
  });

  testWidgets('elegir bandas persiste el modo y muestra la calibración',
      (tester) async {
    final (power, _, locale) = await boot(tester);
    await pumpSettings(tester, power: power, locale: locale);

    final chip = find.text('Bandas crudas');
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();

    // La persistencia en disco la cubren los tests del controlador: aquí el
    // tap ocurre en un zone de tiempo falso y el write real no completaría.
    expect(power.mode, EegPowerMode.bands);
    expect(find.text('Recalibrar'), findsOneWidget);
    expect(find.textContaining('Calibrando'), findsOneWidget);
    expect(find.textContaining('β/(α+θ)'), findsOneWidget);
  });

  testWidgets('volver a eSense oculta la calibración', (tester) async {
    final (power, _, locale) = await boot(tester, mode: EegPowerMode.bands);
    await pumpSettings(tester, power: power, locale: locale);
    expect(find.text('Recalibrar'), findsOneWidget);

    await tester.tap(find.text('eSense (NeuroSky)'));
    await tester.pump();

    expect(power.mode, EegPowerMode.esense);
    expect(find.text('Recalibrar'), findsNothing);
  });
}
