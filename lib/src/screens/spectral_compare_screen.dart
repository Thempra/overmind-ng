import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../eeg/eeg_data.dart';
import '../eeg/spectrum.dart';
import '../eeg/spectrum_compare.dart';
import '../i18n/l10n.dart';
import '../state/eeg_store.dart';

/// Which band numbers to show in the comparison screen.
enum SpectralView { asic, own, both }

/// Compares the ThinkGear ASIC band powers (`0x83`) with Overmind's own
/// Welch pipeline ([ownBands]) over the last 4 s of RAW_WAVE, once per
/// second. Shows, per band: Pearson `r` and Bland–Altman bias / limits of
/// agreement on log10 relative shares (see [AgreementStats]).
class SpectralCompareScreen extends StatefulWidget {
  const SpectralCompareScreen({super.key, required this.slot});

  final int slot;

  @override
  State<SpectralCompareScreen> createState() => _SpectralCompareScreenState();
}

class _SpectralCompareScreenState extends State<SpectralCompareScreen> {
  static const int windowSeconds = 4;
  static const int maxPoints = 120;

  Timer? _timer;
  SpectralView _view = SpectralView.both;

  final Map<String, List<double>> _asic = {
    for (final k in kAsicToOwnBands.keys) k: [],
  };
  final Map<String, List<double>> _own = {
    for (final k in kAsicToOwnBands.keys) k: [],
  };
  double _peakHz = 0;
  bool _hasData = false;
  int _used = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sample() {
    if (!mounted) return;
    final eeg = context.read<EegStore>().devices[widget.slot];
    final buf = eeg?.rawWaveBuffer;
    if (eeg == null) return;
    final int need = (windowSeconds * kRawSampleRate).round();
    final values = buf?.values() ?? const <int>[];
    if (values.length < need) return;
    final window = values
        .sublist(values.length - need)
        .map((v) => v.toDouble())
        .toList();

    final asic = asicRelativeShares(
      delta: eeg.rawDelta,
      theta: eeg.rawTheta,
      alphaLow: eeg.rawLowAlpha,
      alphaHigh: eeg.rawHighAlpha,
      betaLow: eeg.rawLowBeta,
      betaHigh: eeg.rawHighBeta,
      gammaLow: eeg.rawLowGamma,
      gammaHigh: eeg.rawHighGamma,
    );
    final own = ownRelativeShares(ownBands(window).relative);
    final psd = welchPsd(detrend(List<double>.of(window)));

    setState(() {
      _hasData = true;
      _used = math.min(maxPoints, _used + 1);
      _peakHz = psd.peakHz();
      for (final k in kAsicToOwnBands.keys) {
        _asic[k]!.add(asic[k] ?? 0);
        _own[k]!.add(own[k] ?? 0);
        if (_asic[k]!.length > maxPoints) {
          _asic[k]!.removeAt(0);
          _own[k]!.removeAt(0);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LocaleController>().s;
    final eeg = context.select<EegStore, EegData?>((st) => st.devices[widget.slot]);
    final name = eeg?.name ?? s.device;

    return Scaffold(
      appBar: AppBar(title: Text('${s.spectralCompare} — $name')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<SpectralView>(
            segments: [
              ButtonSegment(value: SpectralView.asic, label: Text(s.spectralAsic)),
              ButtonSegment(value: SpectralView.own, label: Text(s.spectralOwn)),
              ButtonSegment(value: SpectralView.both, label: Text(s.spectralBoth)),
            ],
            selected: {_view},
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
          const SizedBox(height: 12),
          Text(
            _hasData
                ? '${s.spectralWindow} ${windowSeconds}s · ${s.spectralPeak} ${_peakHz.toStringAsFixed(1)} Hz · $_used/${maxPoints}'
                : s.spectralWaiting,
            style: TextStyle(fontSize: 12, color: Theme.of(context).disabledColor),
          ),
          const SizedBox(height: 12),
          for (final band in kAsicToOwnBands.keys)
            _BandAgreement(
              band: band,
              asic: _asic[band]!,
              own: _own[band]!,
              view: _view,
            ),
          const SizedBox(height: 12),
          Text(
            s.spectralFootnote,
            style: TextStyle(fontSize: 11, color: Theme.of(context).disabledColor),
          ),
        ],
      ),
    );
  }
}

class _BandAgreement extends StatelessWidget {
  const _BandAgreement({
    required this.band,
    required this.asic,
    required this.own,
    required this.view,
  });

  final String band;
  final List<double> asic;
  final List<double> own;
  final SpectralView view;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LocaleController>().s;
    final a = agreement(asic, own);
    final lastAsic = asic.isEmpty ? 0.0 : asic.last;
    final lastOwn = own.isEmpty ? 0.0 : own.last;
    final showAsic = view != SpectralView.own;
    final showOwn = view != SpectralView.asic;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              band.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (showAsic)
                  Expanded(child: Text('ASIC ${(lastAsic * 100).toStringAsFixed(1)} %')),
                if (showOwn)
                  Expanded(child: Text('${s.spectralOwn} ${(lastOwn * 100).toStringAsFixed(1)} %')),
              ],
            ),
            if (a != null && a.usable) ...[
              const SizedBox(height: 4),
              Text(
                'r = ${a.r.toStringAsFixed(2)} · ${s.spectralBias} ${a.bias.toStringAsFixed(2)} · LoA '
                '[${a.lowerLoA.toStringAsFixed(2)}, ${a.upperLoA.toStringAsFixed(2)}] · n = ${a.n}',
                style: TextStyle(fontSize: 11, color: Theme.of(context).disabledColor),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
