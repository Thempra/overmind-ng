import 'package:flutter/foundation.dart';

import 'eeg_data.dart';
import 'signal_quality.dart';

/// Types of timestamped experimental events (issue #4).
enum EegEventType {
  /// User-labelled point in time (`eyes closed`, `task`, `rest`).
  marker,
  blink,
  signalLost,
  signalRestored,
  calibrationStart,
  calibrationEnd,
  modeChange,
  gameStart,
  gameEnd,
}

extension EegEventTypeId on EegEventType {
  /// Stable identifier written to `events.csv` (never the Dart `name`, so a
  /// rename cannot silently change the file format).
  String get id => switch (this) {
        EegEventType.marker => 'marker',
        EegEventType.blink => 'blink',
        EegEventType.signalLost => 'signal_lost',
        EegEventType.signalRestored => 'signal_restored',
        EegEventType.calibrationStart => 'calibration_start',
        EegEventType.calibrationEnd => 'calibration_end',
        EegEventType.modeChange => 'mode_change',
        EegEventType.gameStart => 'game_start',
        EegEventType.gameEnd => 'game_end',
      };
}

/// Who produced the event. Matches the `source` column of `events.csv`.
enum EegEventSource { manual, game, device, quality }

extension EegEventSourceId on EegEventSource {
  String get id => switch (this) {
        EegEventSource.manual => 'manual',
        EegEventSource.game => 'game',
        EegEventSource.device => 'device',
        EegEventSource.quality => 'quality',
      };
}

/// A labelled point in time with **two** clocks: the monotonic one used to
/// order events and to map to `t_ms`, and the wall-clock instant when it
/// happened (ISO-8601 UTC) so exports can be aligned with stimulus logs.
@immutable
class EegEvent {
  const EegEvent({
    required this.tMonoUs,
    required this.tWall,
    required this.type,
    required this.label,
    required this.source,
  });

  final int tMonoUs;
  final DateTime tWall;
  final EegEventType type;
  final String label;
  final EegEventSource source;

  String get tWallIso => tWall.toUtc().toIso8601String();

  Map<String, dynamic> toJson() => {
        't_mono_us': tMonoUs,
        't_wall_iso': tWallIso,
        'type': type.id,
        'label': label,
        'source': source.id,
      };

  @override
  String toString() => 'EegEvent(${type.id}, $label, ${tMonoUs}us)';
}

/// Ordered, duplicate-free log of [EegEvent]s on a single monotonic clock.
///
/// Local only: nothing here talks to the network.
class EegEventLog extends ChangeNotifier {
  EegEventLog({Stopwatch? clock, DateTime Function()? wallClock})
      : clock = clock ?? (Stopwatch()..start()),
        _wallClock = wallClock ?? DateTime.now {
    if (!this.clock.isRunning) this.clock.start();
  }

  /// The single monotonic clock shared by the log and anything that needs to
  /// place itself on the same time axis (e.g. `SessionRecorder`).
  final Stopwatch clock;
  final DateTime Function() _wallClock;

  final List<EegEvent> _events = [];

  /// Monotonic microseconds right now (0 at the log's creation).
  int get nowUs => clock.elapsedMicroseconds;

  List<EegEvent> get events => List.unmodifiable(_events);
  int get length => _events.length;
  bool get isEmpty => _events.isEmpty;

  /// Adds an event unless the previous one has the same type and label and
  /// happened less than [minGapUs] ago (de-bounces a flapping sensor or a
  /// double tap).
  ///
  /// Insertion keeps the log sorted by [EegEvent.tMonoUs]: events almost
  /// always arrive in order, but a late one (e.g. an async callback) is
  /// placed where it belongs instead of at the end.
  EegEvent? add(
    EegEventType type,
    String label, {
    EegEventSource source = EegEventSource.manual,
    int minGapUs = 0,
  }) {
    final us = nowUs;
    if (minGapUs > 0 && _events.isNotEmpty) {
      for (var i = _events.length - 1; i >= 0; i--) {
        final prev = _events[i];
        if (us - prev.tMonoUs > minGapUs) break;
        if (prev.type == type && prev.label == label) return null;
      }
    }
    final event = EegEvent(
      tMonoUs: us,
      tWall: _wallClock(),
      type: type,
      label: label,
      source: source,
    );
    var at = _events.length;
    while (at > 0 && _events[at - 1].tMonoUs > us) {
      at--;
    }
    _events.insert(at, event);
    notifyListeners();
    return event;
  }

  /// Events at or after [sinceUs], oldest first.
  List<EegEvent> since(int sinceUs) =>
      [for (final e in _events) if (e.tMonoUs >= sinceUs) e];

  /// Removes everything at or after [sinceUs] (used when a recording ends and
  /// the log is trimmed to keep memory bounded).
  void dropBefore(int beforeUs) {
    final before = _events.length;
    _events.removeWhere((e) => e.tMonoUs < beforeUs);
    if (_events.length != before) notifyListeners();
  }

  void clear() {
    if (_events.isEmpty) return;
    _events.clear();
    notifyListeners();
  }
}

/// Turns raw device state into automatic events: `blink` on every new
/// `0xD7`, `signal_lost` / `signal_restored` on quality transitions.
///
/// Attach to an [EegData] and detach it when done (`dispose`). The debounce
/// gaps stop a blinking LED or a flapping contact from flooding the log.
class EegEventObserver {
  EegEventObserver(
    this.log, {
    this.blinkMinGapUs = 250000,
    this.signalMinGapUs = 500000,
    this.onEvent,
  });

  final EegEventLog log;
  final int blinkMinGapUs;
  final int signalMinGapUs;

  /// Optional callback for every event added by this observer.
  final void Function(EegEvent e)? onEvent;

  EegData? _device;
  int _lastBlinkSeq = 0;
  SignalQuality _lastQuality = SignalQuality.unknown;
  bool _lost = false;

  bool get signalLost => _lost;

  void attach(EegData device) {
    detach();
    _device = device;
    _lastBlinkSeq = device.blinkSeq;
    _lastQuality = device.signalQuality;
    device.addListener(_onChange);
  }

  void detach() {
    _device?.removeListener(_onChange);
    _device = null;
  }

  void dispose() => detach();

  void _onChange() {
    final d = _device;
    if (d == null) return;
    if (d.blinkSeq != _lastBlinkSeq) {
      _lastBlinkSeq = d.blinkSeq;
      _emit(EegEventType.blink, '${d.blinkStrength}', EegEventSource.device,
          blinkMinGapUs);
    }
    final q = d.signalQuality;
    if (q != _lastQuality) {
      final wasLost = _lost;
      _lastQuality = q;
      if (q == SignalQuality.offline || q == SignalQuality.unknown) {
        _lost = true;
        if (!wasLost) {
          _emit(EegEventType.signalLost, q.name, EegEventSource.quality,
              signalMinGapUs);
        }
      } else {
        _lost = false;
        if (wasLost) {
          _emit(EegEventType.signalRestored, q.name, EegEventSource.quality,
              signalMinGapUs);
        }
      }
    }
  }

  void _emit(EegEventType type, String label, EegEventSource source, int gap) {
    final e = log.add(type, label, source: source, minGapUs: gap);
    if (e != null) onEvent?.call(e);
  }
}
