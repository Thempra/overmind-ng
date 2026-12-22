import 'dart:typed_data';

import 'session_export.dart';

/// EDF+ (European Data Format, continuous) export of a [SessionExport].
///
/// Pure Dart, no dependencies, no network: the writer only reads the data
/// already held by the session and returns bytes. Opening the result in
/// MNE / pyedflib / Sleep is a local file operation done by the user.
///
/// Subset written (documented in `docs/science/data-format.md`):
/// * One 1-second data record per second of session (the native rate of the
///   1 Hz band channels), header reserved field `EDF+C`.
/// * Channel `EEG Fp1` with the RAW_WAVE stream (only when raw samples exist).
/// * The 1 Hz channels: attention, meditation, poor signal and the eight
///   raw ASIC band powers (optional, [includeBands]).
/// * Last channel `EDF Annotations` with the event log: one timekeeping TAL
///   per record plus one TAL per marker.
///
/// EDF+ cannot store irregular sampling. RAW samples are laid on a uniform
/// grid at the channel rate ([EdfOptions.rawRateHz], else
/// [SessionMetadata.rawRateHz], else 512 Hz) using their timestamps relative
/// to the first raw sample; any short hole (BLE loss) is filled by holding
/// the previous sample. `raw.csv` keeps the exact timestamps.
const String kEdfDefaultRawRateHz = '512';

/// EDF+ header length in bytes.
const int kEdfHeaderBytes = 256;

/// Duration of one data record, seconds.
const int kEdfRecordSeconds = 1;

/// Options of the EDF+ writer.
class EdfOptions {
  const EdfOptions({
    this.includeBands = true,
    this.rawRateHz,
  });

  /// Write the 1 Hz attention/meditation/poor-signal/band-power channels.
  final bool includeBands;

  /// RAW channel sampling rate; null uses the measured rate in the metadata,
  /// falling back to 512 Hz.
  final double? rawRateHz;
}

class _Channel {
  _Channel({
    required this.label,
    required this.dimension,
    required this.physMin,
    required this.physMax,
    required this.digMin,
    required this.digMax,
    required this.samplesPerRecord,
    required this.values,
    this.isAnnotation = false,
    this.transducer = '',
    this.prefilter = '',
  });

  final String label;
  final String transducer;
  final String dimension;
  final double physMin;
  final double physMax;
  final int digMin;
  final int digMax;
  final int samplesPerRecord;
  final bool isAnnotation;

  /// `samplesPerRecord * nRecords` digital samples (for the annotation
  /// channel: raw bytes stored as 16-bit LE words, one per sample slot).
  final Int16List values;

  final String prefilter;
}

String _field(String s, int n) {
  final trimmed = s.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
  if (trimmed.length >= n) return trimmed.substring(0, n);
  return trimmed.padRight(n, ' ');
}

String _num(double v, [int n = 8]) {
  String s;
  if (v == v.roundToDouble() && v.abs() < 1e12) {
    s = v.round().toString();
  } else {
    s = v
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  if (s.length > n) {
    // Scientific notation if the plain form does not fit (EDF allows it).
    s = v.toStringAsExponential(n - 5);
  }
  return _field(s, n);
}

String _two(int v) => v < 10 ? '0$v' : '$v';

/// EDF+ date field `dd.mm.yy`.
String _edfDate(DateTime utc) =>
    '${_two(utc.day)}.${_two(utc.month)}.${_two(utc.year % 100)}';

/// EDF+ time field `hh.mm.ss`.
String _edfTime(DateTime utc) =>
    '${_two(utc.hour)}.${_two(utc.minute)}.${_two(utc.second)}';

const List<String> _months = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', //
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

String _edfDatePlus(DateTime utc) =>
    '${_two(utc.day)}-${_months[utc.month - 1]}-${utc.year}';

/// BIDS-friendly file name for a session. Only the subject pseudonym is
/// used; the task is the app itself. Result:
/// `sub-<pseudonym>_task-overmind_eeg.edf`.
String edfFileName(SessionMetadata meta) {
  var p = meta.subjectPseudonym.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]+'),
        '',
      );
  if (p.isEmpty) p = 'anon';
  return 'sub-${p}_task-overmind_eeg.edf';
}

/// Encodes one TAL (time-stamped annotation list) as EDF+ bytes.
///
/// [onsetSec] is seconds from the start of the file, [durationSec] null for
/// a point event, [text] the label.
List<int> _tal(double onsetSec, double? durationSec, String text) {
  // EDF+ TAL grammar: `+onset` 0x14 [`duration` 0x14] `annotation` 0x14 0x00.
  // The timekeeping TAL has an empty annotation: `+onset` 0x14 0x14 0x00.
  final out = <int>[0x2b]; // '+'
  out.addAll(_numFixed(onsetSec, 4).codeUnits);
  out.add(0x14);
  if (durationSec != null) {
    out.addAll(_numFixed(durationSec, 4).codeUnits);
  }
  out.add(0x14);
  final clean = text.replaceAll(RegExp(r'[\x00\x14]'), ' ').trim();
  if (clean.isNotEmpty) {
    out.addAll(clean.codeUnits);
  }
  out.add(0x14);
  out.add(0x00);
  return out;
}

String _numFixed(double v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}

/// Builds the EDF+ file of [export] as bytes.
Uint8List buildEdf(SessionExport export, {EdfOptions options = const EdfOptions()}) {
  final meta = export.meta;
  final start = meta.startedAt.toUtc();
  final durationMs = meta.endedAt.difference(meta.startedAt).inMilliseconds;
  final rawRate = options.rawRateHz ?? meta.rawRateHz ?? 512.0;
  final hasRaw = export.raw.isNotEmpty;

  // ---- RAW channel on a uniform grid --------------------------------------
  List<int> rawValues = const [];
  var rawStartMs = export.rawStartMs;
  if (rawStartMs < 0) rawStartMs = 0;
  if (hasRaw) {
    final first = export.raw.first.tUs;
    final last = export.raw.last.tUs;
    final span = last - first;
    final n = (span / 1e6 * rawRate).round() + 1;
    final grid = List<int>.filled(n, 0);
    final set = List<bool>.filled(n, false);
    var prev = 0;
    for (final s in export.raw) {
      var i = ((s.tUs - first) / 1e6 * rawRate).round();
      if (i < 0) i = 0;
      if (i >= n) i = n - 1;
      grid[i] = s.value;
      set[i] = true;
    }
    for (var i = 0; i < n; i++) {
      if (set[i]) {
        prev = grid[i];
      } else {
        grid[i] = prev;
      }
    }
    rawValues = grid;
  }

  // ---- Number of records ---------------------------------------------------
  var endMs = durationMs;
  if (export.records.isNotEmpty) {
    final lastRec = export.records.last.tMs + 1000;
    if (lastRec > endMs) endMs = lastRec;
  }
  for (final m in export.markers) {
    if (m.tMs + 1 > endMs) endMs = m.tMs + 1;
  }
  if (hasRaw) {
    final rawEnd = rawStartMs +
        (rawValues.length / rawRate * 1000).ceil();
    if (rawEnd > endMs) endMs = rawEnd;
  }
  var nRecords = (endMs + kEdfRecordSeconds * 1000 - 1) ~/ (kEdfRecordSeconds * 1000);
  if (nRecords < 1) nRecords = 1;

  // ---- Channels -------------------------------------------------------------
  final channels = <_Channel>[];

  if (hasRaw) {
    final spr = (rawRate * kEdfRecordSeconds).round();
    final total = spr * nRecords;
    final values = Int16List(total);
    for (var i = 0; i < total; i++) {
      // Sample at grid position i - rawStartMs/1000*rate.
      final src = i - (rawStartMs * rawRate / 1000).round();
      if (src >= 0 && src < rawValues.length) {
        values[i] = rawValues[src].clamp(-32768, 32767);
      } else {
        values[i] = 0;
      }
    }
    channels.add(_Channel(
      label: 'EEG Fp1',
      dimension: 'uV',
      physMin: -2048,
      physMax: 2047,
      digMin: -2048,
      digMax: 2047,
      samplesPerRecord: spr,
      values: values,
      transducer: 'MindWave Mobile 2',
      prefilter: 'HP:1Hz DC:1.0',
    ));
  }

  if (options.includeBands) {
    final recs = export.records;
    int pick(int r, double Function(EegRecord) f) {
      final t = r * kEdfRecordSeconds * 1000;
      var v = 0.0;
      for (final rec in recs) {
        if (rec.tMs <= t + kEdfRecordSeconds * 1000 - 1) {
          v = f(rec);
        } else {
          break;
        }
      }
      return v.round();
    }

    final spec = <(String, String, double Function(EegRecord))>[
      ('ATR', 'a.u.', (r) => r.attention.toDouble()),
      ('MED', 'a.u.', (r) => r.meditation.toDouble()),
      ('POOR', 'a.u.', (r) => r.poorSignal.toDouble()),
      ('DLT', 'a.u.', (r) => r.rawDelta),
      ('THT', 'a.u.', (r) => r.rawTheta),
      ('ALA', 'a.u.', (r) => r.rawLowAlpha),
      ('AHA', 'a.u.', (r) => r.rawHighAlpha),
      ('BLB', 'a.u.', (r) => r.rawLowBeta),
      ('BHB', 'a.u.', (r) => r.rawHighBeta),
      ('GLG', 'a.u.', (r) => r.rawLowGamma),
      ('GHG', 'a.u.', (r) => r.rawHighGamma),
    ];
    for (final (label, dim, f) in spec) {
      final phys = [for (var r = 0; r < nRecords; r++) pick(r, f)];
      var lo = phys.reduce((a, b) => a < b ? a : b).toDouble();
      var hi = phys.reduce((a, b) => a > b ? a : b).toDouble();
      if (label == 'ATR' || label == 'MED' || label == 'POOR') {
        lo = 0;
        hi = 100;
      } else {
        lo = 0;
        if (hi <= 0) hi = 1;
      }
      final values = Int16List(nRecords);
      for (var r = 0; r < nRecords; r++) {
        final d = hi == lo
            ? 0
            : ((phys[r] - lo) / (hi - lo) * 32767).round();
        values[r] = d.clamp(0, 32767);
      }
      channels.add(_Channel(
        label: label,
        dimension: dim,
        physMin: lo,
        physMax: hi,
        digMin: 0,
        digMax: 32767,
        samplesPerRecord: kEdfRecordSeconds,
        values: values,
      ));
    }
  }

  // ---- Annotations channel --------------------------------------------------
  final perRecord = <List<int>>[];
  for (var r = 0; r < nRecords; r++) {
    final b = <int>[];
    final recStartSec = r * kEdfRecordSeconds.toDouble();
    // Timekeeping TAL: onset of this record.
    b.addAll(_tal(recStartSec, null, ''));
    for (final m in export.markers) {
      final t = m.tMs / 1000.0;
      if (t >= recStartSec && t < recStartSec + kEdfRecordSeconds) {
        final label = m.label.isEmpty ? m.type : '${m.type}: ${m.label}';
        // EDF+ annotations: onset is seconds from the start of the file.
        b.addAll(_tal(t, null, label));
      }
    }
    perRecord.add(b);
  }
  var maxBytes = 0;
  for (final b in perRecord) {
    if (b.length > maxBytes) maxBytes = b.length;
  }
  if (maxBytes < 2) maxBytes = 2;
  if (maxBytes.isOdd) maxBytes++;
  final sprAnn = maxBytes ~/ 2;
  final ann = Int16List(sprAnn * nRecords);
  for (var r = 0; r < nRecords; r++) {
    final b = perRecord[r];
    for (var i = 0; i < b.length; i += 2) {
      final loByte = b[i];
      final hiByte = i + 1 < b.length ? b[i + 1] : 0;
      ann[r * sprAnn + i ~/ 2] = (loByte | (hiByte << 8)).toSigned(16);
    }
  }
  channels.add(_Channel(
    label: 'EDF Annotations',
    dimension: '',
    physMin: -1,
    physMax: 1,
    digMin: -32768,
    digMax: 32767,
    samplesPerRecord: sprAnn,
    values: ann,
    isAnnotation: true,
  ));

  // ---- Header ---------------------------------------------------------------
  final ns = channels.length;
  final headerBytes = kEdfHeaderBytes + ns * 256;
  final buf = BytesBuilder(copy: false);

  buf.add(_field('0', 8).codeUnits);
  final pseudo = meta.subjectPseudonym.replaceAll(RegExp(r'\s+'), '_');
  // EDF+ patient identification: code, sex, birthdate, name, additional.
  // Unknown code/sex/birthdate use 'X'; only the pseudonym is personal-ish
  // data and it is caller-supplied.
  buf.add(_field('X X X $pseudo', 80).codeUnits);
  // EDF+ recording identification: "Startdate dd-MMM-yyyy admincode
  // technician equipment" (pyedflib and MNE parse the three tokens as the
  // admin code, technician and equipment).
  final recId =
      'Startdate ${_edfDatePlus(start)} overmind Overmind ${meta.headset.isEmpty ? 'MindWave' : meta.headset}';
  buf.add(_field(recId, 80).codeUnits);
  buf.add(_field(_edfDate(start), 8).codeUnits);
  buf.add(_field(_edfTime(start), 8).codeUnits);
  buf.add(_field('$headerBytes', 8).codeUnits);
  buf.add(_field('EDF+C', 44).codeUnits);
  buf.add(_field('$nRecords', 8).codeUnits);
  buf.add(_field('$kEdfRecordSeconds', 8).codeUnits);
  buf.add(_field('$ns', 4).codeUnits);

  for (final c in channels) {
    buf.add(_field(c.label, 16).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field(c.transducer, 80).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field(c.dimension, 8).codeUnits);
  }
  for (final c in channels) {
    buf.add(_num(c.physMin, 8).codeUnits);
  }
  for (final c in channels) {
    buf.add(_num(c.physMax, 8).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field('${c.digMin}', 8).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field('${c.digMax}', 8).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field(c.prefilter, 80).codeUnits);
  }
  for (final c in channels) {
    buf.add(_field('${c.samplesPerRecord}', 8).codeUnits);
  }
  for (var i = 0; i < ns; i++) {
    buf.add(_field('', 32).codeUnits);
  }

  // ---- Data records ---------------------------------------------------------
  for (var r = 0; r < nRecords; r++) {
    for (final c in channels) {
      for (var i = 0; i < c.samplesPerRecord; i++) {
        final w = c.values[r * c.samplesPerRecord + i];
        // EDF stores 16-bit little-endian two's complement integers.
        buf.addByte(w & 0xff);
        buf.addByte((w >> 8) & 0xff);
      }
    }
  }
  return buf.toBytes();
}
