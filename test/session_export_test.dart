import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/data/session_export.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/power_mode.dart';
import 'package:overmind/src/eeg/raw_wave.dart';

EegData _eeg() => EegData(address: 'x', name: 'MindWave', slot: 0);

void main() {
  group('csvField', () {
    test('no quoting for plain values', () {
      expect(csvField('abc'), 'abc');
      expect(csvField(12), '12');
      expect(csvField(null), '');
    });

    test('quotes commas, quotes and newlines (RFC 4180)', () {
      expect(csvField('a,b'), '"a,b"');
      expect(csvField('say "hi"'), '"say ""hi"""');
      expect(csvField('line1\nline2'), '"line1\nline2"');
    });

    test('doubles use a fixed three-decimal rendering', () {
      expect(csvField(1.5), '1.500');
    });
  });

  group('SessionExport serialisation', () {
    SessionExport sample() => SessionExport(
          meta: SessionMetadata(
            startedAt: DateTime.utc(2026, 12, 21, 10),
            endedAt: DateTime.utc(2026, 12, 21, 10, 1),
            headset: 'MindWave Mobile 2',
            powerMode: 'bands',
            subjectPseudonym: 'P-01',
            platform: 'android',
            baselineSamples: 20,
            meanPoorSignal: 12,
            acceptedEpochs: 20,
            rejectedEpochs: 3,
            confidence: 0.87,
            rawSampleCount: 2,
          ),
          records: const [
            EegRecord(
              tMs: 1000,
              poorSignal: 0,
              attention: 63,
              meditation: 41,
              rawDelta: 1000,
              rawTheta: 800,
              rawLowAlpha: 1500,
              rawHighAlpha: 900,
              rawLowBeta: 700,
              rawHighBeta: 600,
              rawLowGamma: 200,
              rawHighGamma: 100,
            ),
            EegRecord(
              tMs: 2000,
              poorSignal: 12,
              attention: 60,
              meditation: 44,
              rawDelta: 900,
              rawTheta: 810,
              rawLowAlpha: 1400,
              rawHighAlpha: 910,
              rawLowBeta: 710,
              rawHighBeta: 610,
              rawLowGamma: 210,
              rawHighGamma: 110,
            ),
          ],
          markers: const [
            MarkerRecord(
                tMs: 1500, type: 'marker', label: 'eyes closed', source: 'manual'),
          ],
          raw: const [RawSample(1000000, -12), RawSample(2000000, 300)],
        );

    test('bands.csv has header, order and one row per record', () {
      final lines = sample().bandsCsv().trim().split('\n');
      expect(lines, hasLength(3));
      expect(lines.first, SessionExport.bandsColumns.join(','));
      expect(lines[1].split(','), [
        '1000', '0', '63', '41', '1000.000', '800.000', '1500.000',
        '900.000', '700.000', '600.000', '200.000', '100.000',
      ]);
    });

    test('events.csv converts monotonic ms to UTC wall clock', () {
      final lines = sample().eventsCsv().trim().split('\n');
      expect(lines.first, SessionExport.eventsColumns.join(','));
      expect(lines[1],
          '1500,2026-12-21T10:00:01.500Z,marker,eyes closed,manual');
    });

    test('objects with commas are quoted in events.csv', () {
      final e = SessionExport(
        meta: SessionMetadata(
          startedAt: DateTime.utc(2026, 1, 1),
          endedAt: DateTime.utc(2026, 1, 1),
          headset: 'h',
          powerMode: 'esense',
          subjectPseudonym: 'p',
        ),
        records: const [],
        markers: const [
          MarkerRecord(tMs: 0, type: 'marker', label: 'a, b', source: 'manual')
        ],
      );
      expect(e.eventsCsv().split('\n')[1],
          '0,2026-01-01T00:00:00.000Z,marker,"a, b",manual');
    });

    test('raw.csv carries t_ms, value and 0-based seq', () {
      final lines = sample().rawCsv().trim().split('\n');
      expect(lines.first, 't_ms,raw,seq');
      expect(lines[1], '1000,-12,0');
      expect(lines[2], '2000,300,1');
    });

    test('session.json is valid JSON with metadata, fields, counts', () {
      final json = jsonDecode(sample().sessionJson()) as Map<String, dynamic>;
      expect(json['formatVersion'], kSessionFormatVersion);
      expect(json['powerMode'], 'bands');
      expect(json['subjectPseudonym'], 'P-01');
      expect(json['startedAt'], '2026-12-21T10:00:00.000Z');
      expect(json['meanPoorSignal'], 12);
      expect((json['counts'] as Map)['bands'], 2);
      expect((json['counts'] as Map)['raw'], 2);
      expect((json['fields'] as Map).keys, containsAll(
          ['bands_csv', 'raw_csv', 'events_csv']));
    });

    test('no MAC address or personal data in metadata', () {
      final json = sample().sessionJson();
      expect(json.contains('AA:BB'), isFalse);
      expect(json.contains('address'), isFalse);
    });

    test('writeTo writes five local files (csv, json and EDF+)', () async {
      final dir = await Directory.systemTemp.createTemp('overmind_export_');
      addTearDown(() => dir.delete(recursive: true));
      final files = await sample().writeTo(dir);
      expect(files.map((f) => f.uri.pathSegments.last).toSet(),
          {'session.json', 'bands.csv', 'events.csv', 'raw.csv',
           'sub-p01_task-overmind_eeg.edf'});
      expect(await files[0].readAsString(), contains('"formatVersion"'));
    });

    test('writeTo skips raw.csv when there are no raw samples', () async {
      final dir = await Directory.systemTemp.createTemp('overmind_export_');
      addTearDown(() => dir.delete(recursive: true));
      final e = SessionExport(
        meta: SessionMetadata(
          startedAt: DateTime.utc(2026),
          endedAt: DateTime.utc(2026),
          headset: 'h',
          powerMode: 'esense',
          subjectPseudonym: 'p',
        ),
        records: const [],
      );
      final files = await e.writeTo(dir);
      expect(files, hasLength(4)); // json, bands, events, edf
      expect(File('${dir.path}/raw.csv').existsSync(), isFalse);
    });

    test('docs/science/example-session matches the serialiser', () async {
      final dir = Directory('docs/science/example-session');
      final export = SessionExport(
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
            tMs: 1000, poorSignal: 0, attention: 62, meditation: 48,
            rawDelta: 152000, rawTheta: 98000, rawLowAlpha: 121000,
            rawHighAlpha: 64000, rawLowBeta: 71000, rawHighBeta: 39000,
            rawLowGamma: 18000, rawHighGamma: 9000,
          ),
          EegRecord(
            tMs: 2000, poorSignal: 12, attention: 65, meditation: 46,
            rawDelta: 148000, rawTheta: 101000, rawLowAlpha: 125000,
            rawHighAlpha: 66000, rawLowBeta: 73000, rawHighBeta: 40000,
            rawLowGamma: 18500, rawHighGamma: 9200,
          ),
        ],
        markers: const [
          MarkerRecord(
              tMs: 1500, type: 'marker', label: 'eyes closed', source: 'manual'),
        ],
        raw: const [
          RawSample(1000000, -12),
          RawSample(1001953, -8),
          RawSample(1003906, 4),
          RawSample(1005859, 11),
        ],
      );
      expect(File('${dir.path}/bands.csv').readAsStringSync(),
          export.bandsCsv());
      expect(File('${dir.path}/events.csv').readAsStringSync(),
          export.eventsCsv());
      expect(File('${dir.path}/raw.csv').readAsStringSync(), export.rawCsv());
      expect(
          jsonDecode(File('${dir.path}/session.json').readAsStringSync()),
          jsonDecode(export.sessionJson()));
    });
  });

  group('SessionRecorder', () {
    test('records readings at monotonic times and computes mean poorSignal',
        () {
      var wall = DateTime.utc(2026, 6, 1, 12);
      final clock = Stopwatch();
      final rec = SessionRecorder(
        wallClock: () => wall,
        clock: clock,
        headset: 'MindWave Mobile 2',
        powerMode: EegPowerMode.bands,
        baselineSamples: 20,
      );
      expect(rec.isRecording, isFalse);
      expect(rec.start(), isTrue);
      expect(rec.start(), isFalse, reason: 'no reinicia una sesión activa');

      final eeg = _eeg()
        ..applyCapture(
          signal: 10,
          attention: 70,
          meditation: 30,
          rawDelta: 100,
          rawTheta: 2,
          rawLowAlpha: 3,
          rawHighAlpha: 4,
          rawLowBeta: 5,
          rawHighBeta: 6,
          rawLowGamma: 7,
          rawHighGamma: 8,
        );
      rec.addReading(eeg, resolvedAttention: 61, resolvedMeditation: 39);
      eeg.signal = 30;
      rec.addReading(eeg, resolvedAttention: 62, resolvedMeditation: 38);
      rec.addMarker('marker', 'eyes closed');

      final out = rec.stop();
      expect(out.records, hasLength(2));
      expect(out.records.first.attention, 61);
      expect(out.records.first.rawHighGamma, 8);
      expect(out.meta.meanPoorSignal, 20);
      expect(out.meta.powerMode, 'bands');
      expect(out.meta.baselineSamples, 20);
      expect(out.meta.startedAt, wall);
      expect(out.markers.single.label, 'eyes closed');
      expect(out.markers.single.source, 'manual');
      expect(rec.isRecording, isFalse);
    });

    test('ignores readings and markers outside a session', () {
      final rec = SessionRecorder(wallClock: () => DateTime.utc(2026));
      rec.addReading(_eeg(), resolvedAttention: 1, resolvedMeditation: 2);
      rec.addMarker('marker', 'x');
      expect(rec.stop().records, isEmpty);
      expect(rec.stop().markers, isEmpty);
    });

    test('copies raw samples from a RawWaveBuffer, capped by rawCapacity', () {
      final buf = RawWaveBuffer(capacity: 10, clock: Stopwatch()..start());
      for (var i = 0; i < 5; i++) {
        buf.add(i);
      }
      final rec = SessionRecorder(
        wallClock: () => DateTime.utc(2026),
        rawCapacity: 3,
      );
      rec.start();
      rec.addRawFrom(buf);
      final out = rec.stop();
      expect(out.raw.map((s) => s.value), [2, 3, 4]);
      expect(out.rawCsv().trim().split('\n').last.endsWith(',2'), isTrue);
    });
  });
}
