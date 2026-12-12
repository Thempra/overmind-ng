import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/power_mode.dart';
import 'package:overmind/src/i18n/l10n.dart';
import 'package:overmind/src/screens/data_analyzer_screen.dart';
import 'package:overmind/src/state/eeg_store.dart';
import 'package:overmind/src/state/power_mode_controller.dart';
import 'package:overmind/src/state/settings_store.dart';
import 'package:overmind/src/theme.dart';
import 'package:provider/provider.dart';

/// El analizador tiene que rotular las series según la fuente activa: si en
/// modo bandas siguiera diciendo "Atención" estaría mintiendo sobre lo que
/// pinta, que es justo lo que esta feature viene a arreglar.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('overmind_analyzer_');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<void> pumpAnalyzer(
    WidgetTester tester, {
    required EegPowerMode mode,
  }) async {
    late PowerModeController power;
    late LocaleController locale;
    await tester.runAsync(() async {
      locale = LocaleController(
        store: LocaleSettingsStore(dirProvider: () async => tmp),
        systemLanguageCode: 'es',
      );
      await locale.load();
      power = PowerModeController(
        store: SettingsStore(dirProvider: () async => tmp),
      );
      await power.load();
      await power.setMode(mode);
    });

    tester.view.physicalSize = const Size(1000, 1600);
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
          home: const DataAnalyzerScreen(slot: 0),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('en eSense el analizador rotula Atención/Meditación',
      (tester) async {
    await pumpAnalyzer(tester, mode: EegPowerMode.esense);
    expect(find.text('Atención'), findsOneWidget);
    expect(find.text('ENG'), findsNothing);
  });

  testWidgets('en bandas el analizador rotula ENG/CAL y la fórmula',
      (tester) async {
    await pumpAnalyzer(tester, mode: EegPowerMode.bands);
    expect(find.text('ENG'), findsOneWidget);
    expect(find.text('CAL'), findsOneWidget);
    expect(find.textContaining('β/(α+θ)'), findsOneWidget);
    expect(find.text('Atención'), findsNothing);
  });
}
