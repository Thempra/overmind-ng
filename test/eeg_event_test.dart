import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/data/session_export.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/eeg_event.dart';

void main() {
  group('EegEventLog', () {
    test('adds events in order with monotonic and wall timestamps', () {
      final wall = DateTime.utc(2026, 12, 21, 12);
      final log = EegEventLog(wallClock: () => wall);
      final e = log.add(EegEventType.marker, 'eyes closed')!;
      expect(e.tMonoUs, greaterThanOrEqualTo(0));
      expect(e.tWallIso, '2026-12-21T12:00:00.000Z');
      expect(e.type.id, 'marker');
      expect(e.source.id, 'manual');
    });

    test('minGap debounces the same type+label but not other types', () {
      final log = EegEventLog();
      expect(log.add(EegEventType.blink, '90', source: EegEventSource.device, minGapUs: 1000000), isNotNull);
      expect(log.add(EegEventType.blink, '90', source: EegEventSource.device, minGapUs: 1000000), isNull);
      expect(log.add(EegEventType.marker, 'x'), isNotNull);
      expect(log.length, 2);
    });

    test('since() and dropBefore() filter by monotonic time', () {
      final log = EegEventLog();
      log.add(EegEventType.marker, 'a');
      final cut = log.nowUs;
      log.add(EegEventType.marker, 'b');
      expect(log.since(cut).map((e) => e.label), ['b']);
      log.dropBefore(cut);
      expect(log.events.map((e) => e.label), ['b']);
    });

    test('event ids are stable strings, not enum names', () {
      expect(EegEventType.signalLost.id, 'signal_lost');
      expect(EegEventType.signalRestored.id, 'signal_restored');
      expect(EegEventType.calibrationStart.id, 'calibration_start');
      expect(EegEventType.modeChange.id, 'mode_change');
      expect(EegEventType.gameEnd.id, 'game_end');
    });

    test('toJson carries both clocks and the ids', () {
      final log = EegEventLog(wallClock: () => DateTime.utc(2026, 1, 2, 3, 4, 5));
      final e = log.add(EegEventType.marker, 'task')!;
      final j = e.toJson();
      expect(j['t_wall_iso'], '2026-01-02T03:04:05.000Z');
      expect(j['type'], 'marker');
      expect(j['label'], 'task');
      expect(j['source'], 'manual');
    });
  });

  group('EegEventObserver', () {
    EegData dev() => EegData(address: 'a', name: 'n', slot: 0);

    test('emits blink on a new blinkSeq and debounces repeats', () {
      final log = EegEventLog();
      final eeg = dev();
      final obs = EegEventObserver(log, blinkMinGapUs: 1000000)..attach(eeg);
      eeg.applyCapture(
        signal: 10, attention: 50, meditation: 50, rawDelta: 1, rawTheta: 1,
        rawLowAlpha: 1, rawHighAlpha: 1, rawLowBeta: 1, rawHighBeta: 1,
        rawLowGamma: 1, rawHighGamma: 1, blinkStrength: 80, blinkDetected: true,
      );
      expect(log.events.where((e) => e.type == EegEventType.blink).length, 1);
      expect(log.events.last.label, '80');
      eeg.applyCapture(
        signal: 10, attention: 50, meditation: 50, rawDelta: 1, rawTheta: 1,
        rawLowAlpha: 1, rawHighAlpha: 1, rawLowBeta: 1, rawHighBeta: 1,
        rawLowGamma: 1, rawHighGamma: 1, blinkStrength: 80, blinkDetected: true,
      );
      expect(log.events.where((e) => e.type == EegEventType.blink).length, 1,
          reason: 'same blink within the debounce gap');
      obs.dispose();
    });

    test('signal lost then restored', () {
      final log = EegEventLog();
      final eeg = dev();
      final obs = EegEventObserver(log, signalMinGapUs: 0)..attach(eeg);
      eeg.applyCapture(
        signal: 200, attention: 0, meditation: 0, rawDelta: 0, rawTheta: 0,
        rawLowAlpha: 0, rawHighAlpha: 0, rawLowBeta: 0, rawHighBeta: 0,
        rawLowGamma: 0, rawHighGamma: 0,
      );
      eeg.applyCapture(
        signal: 10, attention: 50, meditation: 50, rawDelta: 1, rawTheta: 1,
        rawLowAlpha: 1, rawHighAlpha: 1, rawLowBeta: 1, rawHighBeta: 1,
        rawLowGamma: 1, rawHighGamma: 1,
      );
      final types = log.events.map((e) => e.type.id).toList();
      expect(types, containsAll(['signal_lost', 'signal_restored']));
      obs.dispose();
    });

    test('detach stops emitting', () {
      final log = EegEventLog();
      final eeg = dev();
      final obs = EegEventObserver(log, blinkMinGapUs: 0)..attach(eeg);
      obs.detach();
      eeg.applyCapture(
        signal: 10, attention: 50, meditation: 50, rawDelta: 1, rawTheta: 1,
        rawLowAlpha: 1, rawHighAlpha: 1, rawLowBeta: 1, rawHighBeta: 1,
        rawLowGamma: 1, rawHighGamma: 1, blinkStrength: 80, blinkDetected: true,
      );
      expect(log.isEmpty, isTrue);
    });
  });

  group('SessionRecorder + EegEventLog', () {
    test('events since start land in events.csv with relative t_ms', () {
      final wall = DateTime.utc(2026, 12, 21, 10);
      final log = EegEventLog(wallClock: () => wall);
      log.add(EegEventType.marker, 'before'); // before the session starts
      final rec = SessionRecorder(
        wallClock: () => wall,
        clock: log.clock,
        eventLog: log,
        rawCapacity: 0,
      );
      expect(rec.start(), isTrue);
      log.add(EegEventType.marker, 'eyes closed');
      log.add(EegEventType.gameStart, 'relax', source: EegEventSource.game);
      final out = rec.stop();
      expect(out.markers.map((m) => m.label), ['eyes closed', 'relax']);
      expect(out.markers.every((m) => m.tMs >= 0), isTrue);
      final csv = out.eventsCsv();
      expect(csv.split('\n').first, SessionExport.eventsColumns.join(','));
      expect(csv, contains('eyes closed'));
      expect(csv, contains('game_start'));
    });

    test('pullEvents is incremental (no duplicates on repeated calls)', () {
      final wall = DateTime.utc(2026, 12, 21, 10);
      final log = EegEventLog(wallClock: () => wall);
      final rec = SessionRecorder(
        wallClock: () => wall,
        clock: log.clock,
        eventLog: log,
      );
      rec.start();
      log.add(EegEventType.marker, 'a');
      rec.pullEvents();
      rec.pullEvents();
      log.add(EegEventType.marker, 'b');
      rec.pullEvents();
      final out = rec.stop();
      expect(out.markers.map((m) => m.label), ['a', 'b']);
    });
  });
}
