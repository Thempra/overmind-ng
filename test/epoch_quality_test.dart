import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/band_power.dart';
import 'package:overmind/src/eeg/eeg_data.dart';
import 'package:overmind/src/eeg/power_source.dart';
import 'package:overmind/src/eeg/power_mode.dart';

BandPowers bands({
  double delta = 1000,
  double theta = 500,
  double lowAlpha = 300,
  double highAlpha = 200,
  double lowBeta = 400,
  double highBeta = 200,
  double lowGamma = 100,
  double highGamma = 50,
}) =>
    BandPowers(
      delta: delta,
      theta: theta,
      lowAlpha: lowAlpha,
      highAlpha: highAlpha,
      lowBeta: lowBeta,
      highBeta: highBeta,
      lowGamma: lowGamma,
      highGamma: highGamma,
    );

/// Minimal EegData carrying the given band powers and poorSignal.
EegData device({
  double delta = 1000,
  double lowBeta = 400,
  double highBeta = 200,
  int signal = 10,
  bool contact = true,
}) {
  final e = EegData(address: 'a', name: 'n', slot: 0);
  e.applyCapture(
    signal: contact ? signal : 200,
    attention: 50,
    meditation: 50,
    rawDelta: delta,
    rawTheta: 500,
    rawLowAlpha: 300,
    rawHighAlpha: 200,
    rawLowBeta: lowBeta,
    rawHighBeta: highBeta,
    rawLowGamma: 100,
    rawHighGamma: 50,
  );
  return e;
}

void main() {
  group('Epoch screening', () {
    EpochScreen screen(BandPowers p, {int poorSignal = 0, EpochQuality? q}) =>
        BandBaseline(target: 99, epochQuality: q)
            .evaluate(p, poorSignal: poorSignal);

    test('a clean epoch with good contact is accepted', () {
      final s = screen(bands());
      expect(s.accepted, isTrue);
      expect(s.score, greaterThan(0.5));
    });

    test('no signal is rejected as no_signal', () {
      final s = screen(BandPowers.empty);
      expect(s.rejection, EpochRejection.noSignal);
      expect(s.score, 0);
      expect(s.rejection.id, 'no_signal');
    });

    test('a zero band is rejected as invalid_band', () {
      final s = screen(bands(delta: 0));
      expect(s.rejection, EpochRejection.invalidBand);
    });

    test('poor contact above the threshold is rejected, below accepted', () {
      expect(screen(bands(), poorSignal: 31).rejection,
          EpochRejection.poorContact);
      expect(screen(bands(), poorSignal: 30).accepted, isTrue);
    });

    test('blink-like delta dominance is rejected as artefact', () {
      final blink = bands(delta: 100000);
      expect(blink.delta / blink.total, greaterThan(0.85));
      final s = screen(blink);
      expect(s.rejection, EpochRejection.artefact);
    });

    test('artefact threshold is tunable', () {
      final s = screen(bands(delta: 100000),
          q: const EpochQuality(deltaDominance: 0.99));
      expect(s.accepted, isTrue);
    });
  });

  group('BandBaseline robustness', () {
    test('injected blinks and drift do not move the baseline', () {
      final rng = math.Random(7);
      final clean = BandBaseline(target: 10);
      final dirty = BandBaseline(target: 10);
      // 10 clean epochs, then the dirty one sees the same plus noise.
      for (var i = 0; i < 10; i++) {
        final jitter = 1 + (rng.nextDouble() - 0.5) * 0.1;
        final p = bands(
          delta: 1000 * jitter,
          lowBeta: 400 * jitter,
          highBeta: 200 * jitter,
        );
        clean.add(p);
        dirty.add(p);
        // Blink: delta x50 — must be screened out.
        dirty.add(bands(delta: 50000, lowBeta: 400, highBeta: 200));
        // Drift: slow increase of theta — screened as artefact only when
        // delta dominates; here it must not bias the scored ratio much.
        dirty.add(bands(delta: 1000 * jitter * 1.2));
      }
      expect(clean.isReady, isTrue);
      expect(dirty.isReady, isTrue);
      expect(dirty.rejected, greaterThanOrEqualTo(5));
      // Scores of a clean probe agree within a few points.
      final probe = bands();
      expect(dirty.scoreEngagement(probe)!,
          closeTo(clean.scoreEngagement(probe)!, 5));
      expect(dirty.scoreRelax(probe)!,
          closeTo(clean.scoreRelax(probe)!, 5));
    });

    test('accepted/rejected counters add up to offered', () {
      final b = BandBaseline(target: 50);
      for (var i = 0; i < 5; i++) {
        b.add(bands());
      }
      b.add(bands(delta: 90000));
      b.add(BandPowers.empty);
      expect(b.accepted, 5);
      expect(b.rejected, 2);
      expect(b.offered, 7);
      expect(b.rejectionCounts[EpochRejection.artefact], 1);
      expect(b.rejectionCounts[EpochRejection.noSignal], 1);
    });

    test('poorSignal is forwarded to the screen', () {
      final b = BandBaseline(target: 5);
      b.add(bands(), poorSignal: 150);
      expect(b.samples, 0);
      expect(b.lastRejection, EpochRejection.poorContact);
      b.add(bands(), poorSignal: 20);
      expect(b.samples, 1);
      expect(b.lastRejection, EpochRejection.none);
    });

    test('outlier rule kicks in only after the minimum epochs', () {
      final b = BandBaseline(target: 20);
      for (var i = 0; i < 4; i++) {
        b.add(bands());
      }
      // Now a 10x beta spike is an outlier against the running reference.
      b.add(bands(lowBeta: 4000, highBeta: 2000));
      expect(b.lastRejection, EpochRejection.outlier);
      expect(b.samples, 4);
    });

    test('reset clears counters and rejection counts', () {
      final b = BandBaseline(target: 3);
      b.add(bands());
      b.add(bands(delta: 90000));
      expect(b.rejected, 1);
      b.reset();
      expect(b.offered, 0);
      expect(b.rejected, 0);
      expect(b.rejectionCounts, isEmpty);
    });

    test('counters survive a JSON round trip', () {
      final b = BandBaseline(target: 6);
      for (var i = 0; i < 4; i++) {
        b.add(bands());
      }
      b.add(bands(delta: 90000));
      final r = BandBaseline.fromJson(b.toJson());
      expect(r.accepted, 4);
      expect(r.rejected, 1);
      expect(r.offered, 5);
      expect(r.rejectionCounts[EpochRejection.artefact], 1);
    });
  });

  group('Uncertainty', () {
    test('bootstrap median CI is deterministic and brackets the median', () {
      final xs = [for (var i = 0; i < 20; i++) math.log(0.8 + i * 0.01)];
      final a = bootstrapMedianCI(xs)!;
      final b = bootstrapMedianCI(xs)!;
      expect(a.median, b.median);
      expect(a.low, b.low);
      expect(a.high, b.high);
      expect(a.low, lessThanOrEqualTo(a.median));
      expect(a.high, greaterThanOrEqualTo(a.median));
    });

    test('wider spread gives a wider CI', () {
      final tight = [for (var i = 0; i < 20; i++) 1.0 + i * 0.001];
      final wide = [for (var i = 0; i < 20; i++) (i - 10) * 0.2];
      expect(bootstrapMedianCI(tight)!.halfWidth,
          lessThan(bootstrapMedianCI(wide)!.halfWidth));
    });

    test('fewer than 3 values gives null', () {
      expect(bootstrapMedianCI([1.0, 2.0]), isNull);
    });

    test('confidence is null while calibrating, 0..1 once ready', () {
      final b = BandBaseline(target: 8);
      expect(b.confidence, isNull);
      for (var i = 0; i < 8; i++) {
        b.add(bands(lowBeta: 400 + i * 5.0));
      }
      final c = b.confidence;
      expect(c, isNotNull);
      expect(c!, inInclusiveRange(0, 1));
    });

    test('identical samples give a narrow CI and high confidence', () {
      final b = BandBaseline(target: 8);
      for (var i = 0; i < 8; i++) {
        b.add(bands());
      }
      expect(b.engagementCI!.halfWidth, closeTo(0, 1e-9));
      expect(b.confidence, closeTo(1, 1e-9));
    });
  });

  group('EegPower exposes confidence and CAL, never a silent 50/50', () {
    test('bands mode while calibrating: 50/50 but calibrating=true and counts',
        () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 5),
        mode: EegPowerMode.bands,
      );
      final p = r.resolve(device());
      expect(p.calibrating, isTrue);
      expect(p.attention, 50);
      expect(p.meditation, 50);
      expect(p.confidence, isNull);
      expect(p.offeredEpochs, 1);
      expect(p.rejectedEpochs, 0);
    });

    test('blinks are counted as rejected and do not fill the baseline', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 4),
        mode: EegPowerMode.bands,
      );
      for (var i = 0; i < 6; i++) {
        r.resolve(device(delta: 90000, contact: true, signal: 10));
      }
      final p = r.resolve(device(delta: 90000));
      expect(p.calibrating, isTrue);
      expect(p.baselineSamples, 0);
      expect(p.rejectedEpochs, greaterThan(0));
    });

    test('once ready, confidence is reported and values leave 50/50', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 4),
        mode: EegPowerMode.bands,
      );
      for (var i = 0; i < 4; i++) {
        r.resolve(device(lowBeta: 400 + i * 20.0));
      }
      final p = r.resolve(device(lowBeta: 700, highBeta: 350));
      expect(p.calibrating, isFalse);
      expect(p.confidence, isNotNull);
      expect(p.attention, isNot(50));
      expect(p.unavailable, isFalse);
    });

    test('no contact reports unavailable, not a score', () {
      final r = EegPowerResolver(
        baseline: BandBaseline(target: 2),
        mode: EegPowerMode.bands,
      );
      final p = r.resolve(device(contact: false));
      expect(p.unavailable, isTrue);
      expect(p.calibrating, isTrue);
    });
  });
}
