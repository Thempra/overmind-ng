import 'dart:convert';
import 'dart:io';

import '../eeg/eeg_data.dart';
import '../eeg/eeg_event.dart';
import '../eeg/power_mode.dart';
import '../eeg/raw_wave.dart';
import 'edf_export.dart';

/// Format version of the on-disk session export. Bump on breaking changes.
const int kSessionFormatVersion = 1;

/// Application version written into session metadata.
const String kSessionAppVersion = '1.3.0';

/// One 1 Hz "bands" sample: the values the app actually shows, in raw ASIC
/// units plus the resolved 0-100 power pair and the link quality.
class EegRecord {
  const EegRecord({
    required this.tMs,
    required this.poorSignal,
    required this.attention,
    required this.meditation,
    required this.rawDelta,
    required this.rawTheta,
    required this.rawLowAlpha,
    required this.rawHighAlpha,
    required this.rawLowBeta,
    required this.rawHighBeta,
    required this.rawLowGamma,
    required this.rawHighGamma,
  });

  /// Milliseconds since session start (monotonic clock).
  final int tMs;
  final int poorSignal;

  /// Resolved 0-100 power pair as shown by the active power mode.
  final int attention;
  final int meditation;

  /// Raw ASIC (0x83) band powers, arbitrary units (chip gain not documented).
  final double rawDelta;
  final double rawTheta;
  final double rawLowAlpha;
  final double rawHighAlpha;
  final double rawLowBeta;
  final double rawHighBeta;
  final double rawLowGamma;
  final double rawHighGamma;
}

/// A labelled point in time. [source] is one of `manual`, `game`, `device`,
/// `quality`.
class MarkerRecord {
  const MarkerRecord({
    required this.tMs,
    required this.type,
    required this.label,
    required this.source,
  });

  final int tMs;
  final String type;
  final String label;
  final String source;
}

/// Escapes one CSV field (RFC 4180): quotes when the value contains a comma,
/// quote, CR or LF; embedded quotes are doubled. `null` becomes an empty field.
String csvField(Object? value) {
  if (value == null) return '';
  final text = value is double ? value.toStringAsFixed(3) : value.toString();
  final needsQuotes = text.contains(',') ||
      text.contains('"') ||
      text.contains('\n') ||
      text.contains('\r');
  if (!needsQuotes) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _csvLine(Iterable<Object?> fields) => fields.map(csvField).join(',');

/// Metadata block written to `session.json`. No personal data: the subject is
/// a caller-supplied pseudonym and the headset is identified by name only
/// (never by MAC address).
class SessionMetadata {
  const SessionMetadata({
    required this.startedAt,
    required this.endedAt,
    required this.headset,
    required this.powerMode,
    required this.subjectPseudonym,
    this.appVersion = kSessionAppVersion,
    this.locale = 'es',
    this.platform = '',
    this.timezoneOffsetMinutes = 0,
    this.meanPoorSignal = 0,
    this.baselineSamples = 0,
    this.acceptedEpochs = 0,
    this.rejectedEpochs = 0,
    this.confidence,
    this.rawSampleCount = 0,
    this.rawRateHz,
    this.rawDropped = 0,
  });

  final DateTime startedAt;
  final DateTime endedAt;
  final String headset;
  final String powerMode;
  final String subjectPseudonym;
  final String appVersion;
  final String locale;

  /// `Platform.operatingSystem` (`android`, `ios`, `linux`, …).
  final String platform;

  /// Offset from UTC at session start, in minutes.
  final int timezoneOffsetMinutes;
  final int meanPoorSignal;

  /// Number of samples used to learn the band baseline (0 for eSense mode).
  final int baselineSamples;

  /// Epochs accepted/rejected by the quality screen while the baseline was
  /// learning (issue #5). `rejected / (accepted + rejected)` is the share of
  /// unusable epochs in the calibration window.
  final int acceptedEpochs;
  final int rejectedEpochs;

  /// Confidence 0..1 of the band scores at the end of the session, from the
  /// bootstrap CI of the baseline median (null in eSense mode).
  final double? confidence;
  final int rawSampleCount;
  final double? rawRateHz;
  final int rawDropped;

  Map<String, dynamic> toJson() => {
        'formatVersion': kSessionFormatVersion,
        'appVersion': appVersion,
        'platform': platform,
        'headset': headset,
        'locale': locale,
        'timezoneOffsetMinutes': timezoneOffsetMinutes,
        'subjectPseudonym': subjectPseudonym,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'powerMode': powerMode,
        'meanPoorSignal': meanPoorSignal,
        'baselineSamples': baselineSamples,
        'acceptedEpochs': acceptedEpochs,
        'rejectedEpochs': rejectedEpochs,
        'confidence': confidence,
        'rawSampleCount': rawSampleCount,
        'rawRateHz': rawRateHz,
        'rawDropped': rawDropped,
      };
}

/// A complete session ready to serialise. Pure data: no I/O happens in the
/// constructor and nothing here knows about the network.
class SessionExport {
  const SessionExport({
    required this.meta,
    required this.records,
    this.markers = const [],
    this.raw = const [],
    this.rawStartMs = 0,
  });

  final SessionMetadata meta;
  final List<EegRecord> records;
  final List<MarkerRecord> markers;
  final List<RawSample> raw;

  /// Session-clock offset (ms) of the first sample in [raw]. The raw buffer
  /// has its own monotonic clock, so the EDF+ writer needs the anchor; the
  /// value is taken once when [SessionRecorder.addRawFrom] snapshots it.
  final int rawStartMs;

  static const List<String> bandsColumns = [
    't_ms',
    'poor_signal',
    'attention',
    'meditation',
    'delta',
    'theta',
    'alpha_low',
    'alpha_high',
    'beta_low',
    'beta_high',
    'gamma_low',
    'gamma_high',
  ];

  static const List<String> rawColumns = ['t_ms', 'raw', 'seq'];

  static const List<String> eventsColumns = [
    't_ms',
    'utc_iso',
    'type',
    'label',
    'source',
  ];

  String bandsCsv() {
    final b = <String>[_csvLine(bandsColumns)];
    for (final r in records) {
      b.add(_csvLine([
        r.tMs,
        r.poorSignal,
        r.attention,
        r.meditation,
        r.rawDelta,
        r.rawTheta,
        r.rawLowAlpha,
        r.rawHighAlpha,
        r.rawLowBeta,
        r.rawHighBeta,
        r.rawLowGamma,
        r.rawHighGamma,
      ]));
    }
    return '${b.join('\n')}\n';
  }

  String rawCsv() {
    final b = <String>[_csvLine(rawColumns)];
    for (var i = 0; i < raw.length; i++) {
      b.add(_csvLine([raw[i].tUs ~/ 1000, raw[i].value, i]));
    }
    return '${b.join('\n')}\n';
  }

  String eventsCsv() {
    final b = <String>[_csvLine(eventsColumns)];
    final start = meta.startedAt;
    for (final m in markers) {
      final utc = start
          .add(Duration(milliseconds: m.tMs))
          .toUtc()
          .toIso8601String();
      b.add(_csvLine([m.tMs, utc, m.type, m.label, m.source]));
    }
    return '${b.join('\n')}\n';
  }

  /// `session.json`: metadata, field dictionary and units — enough to read the
  /// CSVs without the source code.
  Map<String, dynamic> toJson() => {
        ...meta.toJson(),
        'fields': {
          'bands_csv': {
            't_ms': 'ms since session start (monotonic clock)',
            'poor_signal': 'ThinkGear POOR_SIGNAL 0-200 (0 = good contact)',
            'attention': 'resolved 0-100 power pair (eSense 0x04 or bands)',
            'meditation': 'resolved 0-100 power pair (eSense 0x05 or bands)',
            'delta': 'ASIC 0x83 band power, arbitrary units',
            'theta': 'ASIC 0x83 band power, arbitrary units',
            'alpha_low': 'ASIC 0x83 band power, arbitrary units',
            'alpha_high': 'ASIC 0x83 band power, arbitrary units',
            'beta_low': 'ASIC 0x83 band power, arbitrary units',
            'beta_high': 'ASIC 0x83 band power, arbitrary units',
            'gamma_low': 'ASIC 0x83 band power, arbitrary units',
            'gamma_high': 'ASIC 0x83 band power, arbitrary units',
          },
          'raw_csv': {
            't_ms': 'ms since session start (monotonic clock)',
            'raw': 'signed 16-bit RAW_WAVE (0x80) as sent by the ASIC, 512 Hz',
            'seq': '0-based sample index within the exported raw window',
          },
          'events_csv': {
            't_ms': 'ms since session start (monotonic clock)',
            'utc_iso': 'wall-clock UTC time = startedAt + t_ms',
            'type': 'event type (marker, blink, signal_lost, …)',
            'label': 'free-form label',
            'source': 'manual | game | device | quality',
          },
        },
        'counts': {
          'bands': records.length,
          'raw': raw.length,
          'events': markers.length,
        },
        'records': [
          for (final r in records)
            {
              't_ms': r.tMs,
              'poor_signal': r.poorSignal,
              'attention': r.attention,
              'meditation': r.meditation,
              'delta': r.rawDelta,
              'theta': r.rawTheta,
              'alpha_low': r.rawLowAlpha,
              'alpha_high': r.rawHighAlpha,
              'beta_low': r.rawLowBeta,
              'beta_high': r.rawHighBeta,
              'gamma_low': r.rawLowGamma,
              'gamma_high': r.rawHighGamma,
            },
        ],
        'markers': [
          for (final m in markers)
            {
              't_ms': m.tMs,
              'type': m.type,
              'label': m.label,
              'source': m.source,
            },
        ],
      };

  String sessionJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Writes `session.json`, `bands.csv`, `events.csv`, (when present)
  /// `raw.csv` and the EDF+ file (`sub-<pseudonym>_task-overmind_eeg.edf`)
  /// into [dir]. Local files only — no network, no upload.
  Future<List<File>> writeTo(Directory dir) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    final files = <File>[
      File('${dir.path}/session.json'),
      File('${dir.path}/bands.csv'),
      File('${dir.path}/events.csv'),
    ];
    await files[0].writeAsString(sessionJson());
    await files[1].writeAsString(bandsCsv());
    await files[2].writeAsString(eventsCsv());
    if (raw.isNotEmpty) {
      final rawFile = File('${dir.path}/raw.csv');
      await rawFile.writeAsString(rawCsv());
      files.add(rawFile);
    }
    // EDF+ copy of the same session (issue #12): one file that EEG software
    // can open. Local file, no upload.
    final edfFile = File('${dir.path}/${edfFileName(meta)}');
    await edfFile.writeAsBytes(buildEdf(this));
    files.add(edfFile);
    return files;
  }
}

/// Collects a session in memory from live [EegData] reads. Times are
/// monotonic (a [Stopwatch]); the wall-clock anchor is taken once at
/// [start] so exports can map `t_ms` to UTC.
class SessionRecorder {
  SessionRecorder({
    required DateTime Function() wallClock,
    Stopwatch? clock,
    this.subjectPseudonym = 'anon',
    this.powerMode = EegPowerMode.esense,
    this.headset = '',
    this.baselineSamples = 0,
    this.acceptedEpochs = 0,
    this.rejectedEpochs = 0,
    this.confidence,
    this.rawCapacity = 0,
    EegEventLog? eventLog,
  })  : _wallClock = wallClock,
        _clock = clock ?? eventLog?.clock ?? (Stopwatch()..start()),
        _eventLog = eventLog;

  final DateTime Function() _wallClock;
  final Stopwatch _clock;
  final String subjectPseudonym;
  final EegPowerMode powerMode;
  final String headset;
  final int baselineSamples;

  /// Calibration quality report (issue #5): epochs accepted/rejected by the
  /// screen and the confidence at stop time.
  final int acceptedEpochs;
  final int rejectedEpochs;
  final double? confidence;

  /// How many raw samples to retain (0 = no raw capture in this session).
  final int rawCapacity;

  /// Optional event log on the same monotonic clock: its events since
  /// [start] are merged into `events.csv` (markers, blinks, signal loss,
  /// calibration, game start/end, mode changes).
  final EegEventLog? _eventLog;
  EegEventLog? get eventLog => _eventLog;
  int? _startUs;
  int _eventCount = 0;
  /// Number of entries of the event log already copied into `_markers`.
  int _pulledUpTo = 0;

  final List<EegRecord> _records = [];
  final List<MarkerRecord> _markers = [];
  final List<RawSample> _raw = [];
  int _rawStartMs = 0;
  DateTime? _startedAt;
  int _poorSignalSum = 0;

  bool get isRecording => _startedAt != null;
  int get sampleCount => _records.length;
  int get markerCount => _markers.length;
  int get elapsedMs => _startedAt == null ? 0 : _clock.elapsedMilliseconds;

  /// Starts a new recording; returns false if already recording.
  bool start() {
    if (_startedAt != null) return false;
    _startedAt = _wallClock();
    if (identical(_clock, _eventLog?.clock)) {
      // Shared monotonic clock: do NOT reset it, it is already counting and
      // the event log's timestamps are on it.
      _clock.start();
      _startUs = _clock.elapsedMicroseconds;
    } else {
      _clock.reset();
      _clock.start();
      _startUs = 0;
    }
    _eventCount = 0;
    _pulledUpTo = 0;
    return true;
  }

  /// Captures one 1 Hz reading. [resolvedAttention]/[resolvedMeditation] are
  /// the 0-100 pair the UI shows (eSense or band-mode scores).
  void addReading(
    EegData eeg, {
    required int resolvedAttention,
    required int resolvedMeditation,
  }) {
    if (_startedAt == null) return;
    _poorSignalSum += eeg.signal;
    _records.add(EegRecord(
      tMs: _clock.elapsedMilliseconds,
      poorSignal: eeg.signal,
      attention: resolvedAttention,
      meditation: resolvedMeditation,
      rawDelta: eeg.rawDelta,
      rawTheta: eeg.rawTheta,
      rawLowAlpha: eeg.rawLowAlpha,
      rawHighAlpha: eeg.rawHighAlpha,
      rawLowBeta: eeg.rawLowBeta,
      rawHighBeta: eeg.rawHighBeta,
      rawLowGamma: eeg.rawLowGamma,
      rawHighGamma: eeg.rawHighGamma,
    ));
  }

  /// Adds a labelled marker at the current monotonic time.
  void addMarker(String type, String label, {String source = 'manual'}) {
    if (_startedAt == null) return;
    _markers.add(MarkerRecord(
      tMs: _clock.elapsedMilliseconds,
      type: type,
      label: label,
      source: source,
    ));
  }

  /// Pulls every event from [eventLog] since the last pull into `events.csv`.
  ///
  /// [EegEvent.tMonoUs] becomes `t_ms` relative to the session start; the
  /// wall-clock column is `startedAt + t_ms` (the anchor is taken once, so
  /// the two clocks cannot drift apart inside one file). Events are copied
  /// once: the log keeps running between calls, so a second pull only takes
  /// what is new.
  void pullEvents() {
    final log = _eventLog;
    final startUs = _startUs;
    if (_startedAt == null || log == null || startUs == null) return;
    final all = log.events;
    final from = _pulledUpTo;
    var took = 0;
    for (var i = from; i < all.length; i++) {
      final e = all[i];
      if (e.tMonoUs < startUs) continue;
      _markers.add(MarkerRecord(
        tMs: (e.tMonoUs - startUs) ~/ 1000,
        type: e.type.id,
        label: e.label,
        source: e.source.id,
      ));
      took++;
    }
    _pulledUpTo = all.length;
    if (took > 0) {
      _eventCount += took;
      _markers.sort((a, b) => a.tMs.compareTo(b.tMs));
    }
  }

  /// Copies the tail of [buffer] into the session (up to [rawCapacity]).
  void addRawFrom(RawWaveBuffer? buffer) {
    if (_startedAt == null || buffer == null || rawCapacity <= 0) return;
    final snap = buffer.snapshot();
    if (snap.isNotEmpty) {
      // The buffer clock is not the session clock. The newest sample was
      // taken about when addRawFrom is called, so the first sample sits
      // that far back on the session clock.
      final spanMs = (snap.last.tUs - snap.first.tUs) ~/ 1000;
      final anchor = _clock.elapsedMilliseconds - spanMs;
      _rawStartMs = anchor < 0 ? 0 : anchor;
    }
    _raw
      ..clear()
      ..addAll(snap);
    if (_raw.length > rawCapacity) {
      _raw.removeRange(0, _raw.length - rawCapacity);
    }
  }

  /// Stops the clock and builds the immutable export.
  SessionExport stop() {
    if (_eventLog != null) pullEvents();
    final start = _startedAt ?? _wallClock();
    final end = _startedAt == null
        ? _wallClock()
        : start.add(Duration(milliseconds: _clock.elapsedMilliseconds));
    final n = _records.length;
    final meta = SessionMetadata(
      startedAt: start,
      endedAt: end,
      headset: headset,
      powerMode: powerMode.id,
      subjectPseudonym: subjectPseudonym,
      locale: 'es',
      platform: Platform.isAndroid
          ? 'android'
          : Platform.isIOS
              ? 'ios'
              : Platform.isLinux
                  ? 'linux'
                  : Platform.isMacOS
                      ? 'macos'
                      : Platform.isWindows
                          ? 'windows'
                          : 'unknown',
      timezoneOffsetMinutes: start.timeZoneOffset.inMinutes,
      meanPoorSignal: n == 0 ? 0 : _poorSignalSum ~/ n,
      baselineSamples: baselineSamples,
      acceptedEpochs: acceptedEpochs,
      rejectedEpochs: rejectedEpochs,
      confidence: confidence,
      rawSampleCount: _raw.length,
      rawRateHz: null,
      rawDropped: 0,
    );
    _startedAt = null;
    _startUs = null;
    if (!identical(_clock, _eventLog?.clock)) _clock.stop();
    return SessionExport(
      meta: meta,
      records: List.unmodifiable(_records),
      markers: List.unmodifiable(_markers),
      raw: List.unmodifiable(_raw),
      rawStartMs: _rawStartMs,
    );
  }
}
