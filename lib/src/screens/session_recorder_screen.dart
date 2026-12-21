import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../data/session_export.dart';
import '../eeg/eeg_data.dart';
import '../eeg/eeg_event.dart';
import '../eeg/power_mode.dart';
import '../i18n/l10n.dart';
import '../state/eeg_store.dart';
import '../state/power_mode_controller.dart';
import '../theme.dart';

/// Records a session from a connected headset at 1 Hz and writes it to local
/// files (`session.json`, `bands.csv`, `events.csv` and `raw.csv`).
///
/// Local-first: nothing is uploaded. The privacy note is shown on screen.
class SessionRecorderScreen extends StatefulWidget {
  const SessionRecorderScreen({super.key, required this.slot});

  final int slot;

  @override
  State<SessionRecorderScreen> createState() => _SessionRecorderScreenState();
}

class _SessionRecorderScreenState extends State<SessionRecorderScreen> {
  Timer? _timer;
  SessionRecorder? _recorder;
  bool _busy = false;
  String? _status;
  int _samples = 0;
  final TextEditingController _labelCtrl =
      TextEditingController(text: 'marker');

  @override
  void dispose() {
    _timer?.cancel();
    _labelCtrl.dispose();
    super.dispose();
  }

  EegData? _eeg() => context.read<EegStore>().devices[widget.slot];

  void _start() {
    final power = context.read<PowerModeController>();
    final eeg = _eeg();
    EegEventLog? log;
    try {
      log = context.read<EegEventLog>();
    } catch (_) {
      log = null;
    }
    _recorder = SessionRecorder(
      wallClock: DateTime.now,
      powerMode: power.mode,
      headset: eeg?.name ?? '',
      baselineSamples: power.baseline.samples,
      acceptedEpochs: power.baseline.accepted,
      rejectedEpochs: power.baseline.rejected,
      confidence: power.baseline.confidence,
      rawCapacity: 4096 * 8,
      eventLog: log,
    );
    _recorder!.start();
    _samples = 0;
    _status = null;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final e = _eeg();
      if (e == null || !mounted) return;
      final p = context.read<PowerModeController>().resolve(e);
      _recorder?.addReading(
        e,
        resolvedAttention: p.attention.round(),
        resolvedMeditation: p.meditation.round(),
      );
      setState(() => _samples = _recorder?.sampleCount ?? 0);
    });
    setState(() {});
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _recorder?.addRawFrom(_eeg()?.rawWaveBuffer);
    setState(() {});
  }

  void _mark() {
    final label = _labelCtrl.text.trim();
    final text = label.isEmpty ? 'marker' : label;
    EegEventLog? log;
    try {
      log = context.read<EegEventLog>();
    } catch (_) {
      log = null;
    }
    if (log != null) {
      // One clock for everything: the marker goes into the shared event log
      // and reaches events.csv through SessionRecorder.pullEvents().
      log.add(EegEventType.marker, text, source: EegEventSource.manual);
    } else {
      _recorder?.addMarker('marker', text);
    }
    setState(() {});
  }

  Future<void> _export() async {
    final rec = _recorder;
    if (rec == null || !rec.isRecording || rec.sampleCount == 0) {
      setState(() => _status = 'empty');
      return;
    }
    setState(() => _busy = true);
    try {
      rec.addRawFrom(_eeg()?.rawWaveBuffer);
      final out = rec.stop();
      _timer?.cancel();
      _timer = null;
      final docs = await getApplicationDocumentsDirectory();
      final stamp = out.meta.startedAt
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final dir = Directory('${docs.path}/overmind-sessions/session-$stamp');
      await out.writeTo(dir);
      if (!mounted) return;
      setState(() {
        _status = 'done:${dir.path}';
        _samples = out.records.length;
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'error:$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LocaleController>().s;
    final rec = _recorder;
    final recording = rec?.isRecording ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(s.exportSession)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FilledButton.icon(
                  onPressed: recording ? _stop : _start,
                  icon: Icon(recording ? Icons.stop : Icons.fiber_manual_record),
                  label: Text(recording ? s.stopRecord : s.record),
                ),
                const SizedBox(width: 16),
                if (recording)
                  Text(
                    '${s.recording} · $_samples',
                    style: const TextStyle(
                      color: OvermindColors.p2Red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    controller: _labelCtrl,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: recording ? _mark : null,
                  icon: const Icon(Icons.flag_outlined),
                  label: Text('marker'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: recording && !_busy ? _export : null,
              icon: const Icon(Icons.save_alt),
              label: Text(s.exportSession),
            ),
            const SizedBox(height: 8),
            Text(s.exportHint),
            const SizedBox(height: 8),
            if (_status != null)
              Text(
                _status == 'empty'
                    ? s.exportEmpty
                    : _status!.startsWith('done:')
                        ? '${s.exportDone}: ${_status!.substring(5)}'
                        : _status!,
              ),
            const Spacer(),
            Row(
              children: [
                const Icon(Icons.lock_outline, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.exportPrivacy,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).disabledColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
