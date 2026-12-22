import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/data/edf_export.dart';
import 'package:overmind/src/data/session_export.dart';
import 'package:overmind/src/eeg/raw_wave.dart';

/// Minimal independent EDF+ reader used only by the tests: it does not share
/// code with the writer, so a mistake in the writer that also leaked into a
/// helper would still show up here.
class _EdfHeader {
  _EdfHeader(this.version, this.patient, this.recording, this.startDate,
      this.startTime, this.headerBytes, this.reserved, this.nRecords,
      this.recordSeconds, this.nSignals, this.labels, this.dimensions,
      this.physMin, this.physMax, this.digMin, this.digMax, this.spr);
  final String version;
  final String patient;
  final String recording;
  final String startDate;
  final String startTime;
  final int headerBytes;
  final String reserved;
  final int nRecords;
  final int recordSeconds;
  final int nSignals;
  final List<String> labels;
  final List<String> dimensions;
  final List<double> physMin;
  final List<double> physMax;
  final List<int> digMin;
  final List<int> digMax;
  final List<int> spr;
}

String _s(List<int> b, int off, int len) =>
    String.fromCharCodes(b.sublist(off, off + len)).trim();

_EdfHeader _parse(Uint8List b) {
  expect(b.length, greaterThanOrEqualTo(256));
  expect(_s(b, 0, 8), '0');
  final ns = int.parse(_s(b, 252, 4));
  var o = 256;
  List<String> col(int len) {
    final out = [for (var i = 0; i < ns; i++) _s(b, o + i * len, len)];
    o += ns * len;
    return out;
  }

  final labels = col(16);
  col(80); // transducer
  final dims = col(8);
  final pmin = col(8).map(double.parse).toList();
  final pmax = col(8).map(double.parse).toList();
  final dmin = col(8).map(int.parse).toList();
  final dmax = col(8).map(int.parse).toList();
  col(80); // prefilter
  final spr = col(8).map(int.parse).toList();
  return _EdfHeader(
    _s(b, 0, 8),
    _s(b, 8, 80),
    _s(b, 88, 80),
    _s(b, 168, 8),
    _s(b, 176, 8),
    int.parse(_s(b, 184, 8)),
    _s(b, 192, 44),
    int.parse(_s(b, 236, 8)),
    int.parse(_s(b, 244, 8)),
    ns,
    labels,
    dims,
    pmin,
    pmax,
    dmin,
    dmax,
    spr,
  );
}

/// Digital samples of one non-annotation channel.
List<int> _signal(Uint8List b, _EdfHeader h, int ch) {
  final out = <int>[];
  var off = h.headerBytes;
  for (var r = 0; r < h.nRecords; r++) {
    for (var c = 0; c < h.nSignals; c++) {
      final n = h.spr[c];
      if (c == ch) {
        for (var i = 0; i < n; i++) {
          final lo = b[off + i * 2];
          final hi = b[off + i * 2 + 1];
          out.add((lo | (hi << 8)).toSigned(16));
        }
      }
      off += n * 2;
    }
  }
  return out;
}

/// Annotation strings of the "EDF Annotations" channel, decoded by hand.
List<(double, String)> _annotations(Uint8List b, _EdfHeader h) {
  final ch = h.labels.indexOf('EDF Annotations');
  expect(ch, greaterThanOrEqualTo(0));
  final out = <(double, String)>[];
  var off = h.headerBytes;
  for (var r = 0; r < h.nRecords; r++) {
    for (var c = 0; c < h.nSignals; c++) {
      final n = h.spr[c];
      if (c == ch) {
        final bytes = <int>[];
        for (var i = 0; i < n; i++) {
          bytes
            ..add(b[off + i * 2])
            ..add(b[off + i * 2 + 1]);
        }
        var i = 0;
        while (i < bytes.length) {
          if (bytes[i] != 0x2b) {
            i++;
            continue;
          }
          final end = i + (bytes.sublist(i).indexOf(0));
          final body = String.fromCharCodes(bytes.sublist(i + 1, end));
          final parts = body.split('\x14');
          final onset = double.parse(parts[0]);
          final text = parts.length >= 3 ? parts[2] : '';
          out.add((onset, text));
          i = end + 1;
        }
      }
      off += n * 2;
    }
  }
  return out;
}

SessionExport _sample() => SessionExport(
      meta: SessionMetadata(
        startedAt: DateTime.utc(2026, 12, 21, 10),
        endedAt: DateTime.utc(2026, 12, 21, 10, 0, 3),
        headset: 'MindWave Mobile 2',
        powerMode: 'bands',
        subjectPseudonym: 'P-01',
        platform: 'android',
        timezoneOffsetMinutes: 60,
        meanPoorSignal: 8,
        baselineSamples: 20,
        acceptedEpochs: 20,
        rejectedEpochs: 3,
        confidence: 0.87,
        rawSampleCount: 4,
      ),
      records: const [
        EegRecord(
            tMs: 1000,
            poorSignal: 0,
            attention: 62,
            meditation: 48,
            rawDelta: 152000,
            rawTheta: 98000,
            rawLowAlpha: 121000,
            rawHighAlpha: 64000,
            rawLowBeta: 71000,
            rawHighBeta: 39000,
            rawLowGamma: 18000,
            rawHighGamma: 9000),
        EegRecord(
            tMs: 2000,
            poorSignal: 12,
            attention: 65,
            meditation: 46,
            rawDelta: 148000,
            rawTheta: 101000,
            rawLowAlpha: 125000,
            rawHighAlpha: 66000,
            rawLowBeta: 73000,
            rawHighBeta: 40000,
            rawLowGamma: 18500,
            rawHighGamma: 9200),
      ],
      markers: const [
        MarkerRecord(
            tMs: 1500, type: 'marker', label: 'eyes closed', source: 'manual'),
      ],
      raw: const [
        RawSample(0, -12),
        RawSample(1953, -8),
        RawSample(3906, 4),
        RawSample(5859, 11),
      ],
    );

void main() {
  group('EDF+ header', () {
    test('is 256 + 256*ns bytes, version 0, EDF+C, dates from startedAt', () {
      final h = _parse(buildEdf(_sample()));
      expect(h.version, '0');
      expect(h.reserved, 'EDF+C');
      expect(h.nSignals, 13);
      expect(h.headerBytes, 256 + 256 * 13);
      expect(h.nRecords, 3);
      expect(h.recordSeconds, 1);
      expect(h.startDate, '21.12.26');
      expect(h.startTime, '10.00.00');
      expect(h.recording, startsWith('Startdate 21-DEC-2026'));
      expect(h.patient, contains('P-01'));
    });

    test('no personal data beyond the pseudonym', () {
      final h = _parse(buildEdf(_sample()));
      expect(h.patient.split(' ').where((t) => t.isNotEmpty).toList(),
          ['X', 'X', 'X', 'P-01']);
      expect(h.patient.contains('address'), isFalse);
    });

    test('BIDS-friendly file name from the pseudonym only', () {
      expect(edfFileName(_sample().meta), 'sub-p01_task-overmind_eeg.edf');
      final meta = SessionMetadata(
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
        headset: 'h',
        powerMode: 'esense',
        subjectPseudonym: 'Sujeto 7',
      );
      expect(edfFileName(meta), 'sub-sujeto7_task-overmind_eeg.edf');
      final anon = SessionMetadata(
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
        headset: 'h',
        powerMode: 'esense',
        subjectPseudonym: '---',
      );
      expect(edfFileName(anon), 'sub-anon_task-overmind_eeg.edf');
    });
  });

  group('EDF+ signals', () {
    test('channel list: RAW, 1 Hz channels in order, annotations last', () {
      final h = _parse(buildEdf(_sample()));
      expect(h.labels, [
        'EEG Fp1',
        'ATR',
        'MED',
        'POOR',
        'DLT',
        'THT',
        'ALA',
        'AHA',
        'BLB',
        'BHB',
        'GLG',
        'GHG',
        'EDF Annotations',
      ]);
      expect(h.spr.first, 512);
      expect(h.spr.sublist(1, 12), everyElement(1));
      expect(h.dimensions.first, 'uV');
    });

    test('RAW channel keeps the per-sample values on the 512 Hz grid', () {
      final h = _parse(buildEdf(_sample()));
      final raw = _signal(buildEdf(_sample()), h, 0);
      expect(raw.length, h.spr[0] * h.nRecords);
      expect(raw.sublist(0, 4), [-12, -8, 4, 11]);
      expect(raw.sublist(4, 12), everyElement(0));
    });

    test('1 Hz channels carry the values of each record', () {
      final b = buildEdf(_sample());
      final h = _parse(b);
      List<int> phys(int ch) => [
            for (final d in _signal(b, h, ch))
              ((d - h.digMin[ch]) /
                      (h.digMax[ch] - h.digMin[ch]) *
                      (h.physMax[ch] - h.physMin[ch]) +
                  h.physMin[ch])
                  .round()
          ];
      expect(phys(1), [0, 62, 65]); // attention
      expect(phys(2), [0, 48, 46]); // meditation
      expect(phys(3), [0, 0, 12]); // poor signal
      // Band powers are rescaled by the per-channel physical max.
      expect(h.physMax[4], 152000);
      expect(_signal(b, h, 4)[1], 32767);
      expect(phys(4)[1], 152000);
    });

    test('includeBands=false leaves only the RAW channel and annotations',
        () {
      final b = buildEdf(_sample(), options: const EdfOptions(includeBands: false));
      final h = _parse(b);
      expect(h.labels, ['EEG Fp1', 'EDF Annotations']);
    });

    test('a session without raw samples has no EEG channel', () {
      final e = SessionExport(
        meta: SessionMetadata(
          startedAt: DateTime.utc(2026),
          endedAt: DateTime.utc(2026, 1, 1, 0, 0, 2),
          headset: 'h',
          powerMode: 'esense',
          subjectPseudonym: 'p',
        ),
        records: const [
          EegRecord(
              tMs: 0,
              poorSignal: 0,
              attention: 10,
              meditation: 20,
              rawDelta: 1,
              rawTheta: 1,
              rawLowAlpha: 1,
              rawHighAlpha: 1,
              rawLowBeta: 1,
              rawHighBeta: 1,
              rawLowGamma: 1,
              rawHighGamma: 1)
        ],
      );
      final h = _parse(buildEdf(e));
      expect(h.labels.first, 'ATR');
      expect(h.labels.contains('EEG Fp1'), isFalse);
    });
  });

  group('EDF+ annotations', () {
    test('one timekeeping TAL per record and the markers at their onset', () {
      final b = buildEdf(_sample());
      final h = _parse(b);
      final ann = _annotations(b, h);
      final keep = [
        for (final a in ann)
          if (a.$2.isEmpty) a.$1
      ];
      expect(keep, [0, 1, 2]);
      final markers = [
        for (final a in ann)
          if (a.$2.isNotEmpty) a
      ];
      expect(markers, hasLength(1));
      expect(markers.single.$1, 1.5);
      expect(markers.single.$2, 'marker: eyes closed');
    });

    test('the annotation channel is the last one and is declared as EDF+',
        () {
      final h = _parse(buildEdf(_sample()));
      expect(h.labels.last, 'EDF Annotations');
    });
  });

  group('EDF+ golden', () {
    test('a fixed session produces the same bytes every run', () {
      final a = buildEdf(_sample());
      final c = buildEdf(_sample());
      expect(c, a);
    });

    test('docs/science/golden-session.edf matches the writer', () {
      final file = File('docs/science/golden-session.edf');
      expect(file.existsSync(), isTrue,
          reason: 'run the writer to regenerate the golden');
      expect(file.readAsBytesSync(), buildEdf(_sample()));
    });
  });

  group('SessionExport.writeTo includes the EDF+ file', () {
    test('writes session.json, csv files and the .edf', () async {
      final dir = await Directory.systemTemp.createTemp('overmind_edf_');
      addTearDown(() => dir.delete(recursive: true));
      final files = await _sample().writeTo(dir);
      expect(
        files.map((f) => f.uri.pathSegments.last).toSet(),
        {
          'session.json',
          'bands.csv',
          'events.csv',
          'raw.csv',
          'sub-p01_task-overmind_eeg.edf',
        },
      );
      final edf = File('${dir.path}/sub-p01_task-overmind_eeg.edf');
      expect(edf.readAsBytesSync(), buildEdf(_sample()));
    });
  });
}
