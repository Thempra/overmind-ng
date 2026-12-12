import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../eeg/eeg_data.dart';
import '../eeg/power_mode.dart';
import '../i18n/l10n.dart';
import '../state/eeg_store.dart';
import '../state/power_mode_controller.dart';

/// Port de [DataAnalyzer] (proyecto Android original): gráfica de línea en
/// tiempo real de Atención y Meditación de un dispositivo.
class DataAnalyzerScreen extends StatefulWidget {
  const DataAnalyzerScreen({super.key, required this.slot});

  final int slot;

  @override
  State<DataAnalyzerScreen> createState() => _DataAnalyzerScreenState();
}

class _DataAnalyzerScreenState extends State<DataAnalyzerScreen> {
  static const int maxPoints = 30;
  /// Las series ya vienen resueltas (eSense o bandas): la gráfica no cambia.
  final List<double> _attention = [];
  final List<double> _meditation = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final eeg = context.read<EegStore>().devices[widget.slot];
      if (eeg == null || !mounted) return;
      final power = context.read<PowerModeController>().resolve(eeg);
      setState(() {
        _attention
          ..add(power.attention)
          ..removeAt(0);
        _meditation
          ..add(power.meditation)
          ..removeAt(0);
      });
    });
    // Llenar con ceros iniciales.
    for (var i = 0; i < maxPoints; i++) {
      _attention.add(0);
      _meditation.add(0);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eeg =
        context.select<EegStore, EegData?>((s) => s.devices[widget.slot]);
    final s = context.watch<LocaleController>().s;
    final power = context.watch<PowerModeController>();
    final name = eeg?.name ?? s.device;
    final bands = power.mode == EegPowerMode.bands;

    return Scaffold(
      appBar: AppBar(title: Text('${s.analysis} — $name')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 100,
                  gridData: const FlGridData(show: true),
                  titlesData: const FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles:
                          SideTitles(showTitles: true, reservedSize: 32),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (var i = 0; i < _attention.length; i++)
                          FlSpot(i.toDouble(), _attention[i]),
                      ],
                      color: const Color(0xFF00C800),
                      isCurved: false,
                      barWidth: 2,
                    ),
                    LineChartBarData(
                      spots: [
                        for (var i = 0; i < _meditation.length; i++)
                          FlSpot(i.toDouble(), _meditation[i]),
                      ],
                      color: const Color(0xFF0000C8),
                      isCurved: false,
                      barWidth: 2,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const _LegendDot(Color(0xFF00C800)),
                const SizedBox(width: 6),
                Text(bands ? 'ENG' : s.attention),
                const SizedBox(width: 24),
                const _LegendDot(Color(0xFF0000C8)),
                const SizedBox(width: 6),
                Text(bands ? 'CAL' : s.meditation),
              ],
            ),
            if (bands)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '/100 · ${s.powerFormula}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).disabledColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}
