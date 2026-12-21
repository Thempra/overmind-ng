import 'package:flutter_test/flutter_test.dart';
import 'package:overmind/src/eeg/spectrum_compare.dart';

void main() {
  group('agreement', () {
    test('identical series: r = 1, zero bias, zero LoA spread', () {
      final a = [0.1, 0.2, 0.3, 0.4, 0.5];
      final s = agreement(a, a)!;
      expect(s.r, closeTo(1, 1e-9));
      expect(s.bias, closeTo(0, 1e-9));
      expect(s.sd, closeTo(0, 1e-9));
      expect(s.usable, isTrue);
    });

    test('constant ratio gives bias = log10(ratio) and r = 1', () {
      final a = [1.0, 2.0, 4.0, 8.0];
      final b = [2.0, 4.0, 8.0, 16.0];
      final s = agreement(a, b)!;
      expect(s.r, closeTo(1, 1e-9));
      expect(s.bias, closeTo(0.30103, 1e-4));
      expect(s.sd, closeTo(0, 1e-9));
    });

    test('uncorrelated series give r near 0', () {
      final a = [1.0, 4.0, 2.0, 5.0, 3.0];
      final b = [2.0, 1.0, 5.0, 3.0, 4.0];
      final s = agreement(a, b)!;
      expect(s.r.abs(), lessThan(0.4));
    });

    test('too few points or mismatched lengths are rejected', () {
      expect(agreement([1, 2], [1, 2]), isNull);
      expect(agreement([1, 2, 3], [1, 2]), isNull);
      expect(agreement([1, 2, 3], [1, 2, 3])!.usable, isTrue);
    });

    test('zeros are skipped for the log ratio, r still computed', () {
      final s = agreement([0, 1, 2, 3], [1, 2, 3, 4])!;
      expect(s.r.isFinite, isTrue);
      expect(s.bias.isFinite, isTrue);
    });
  });

  group('band mapping', () {
    test('ASIC shares sum to 1 and combine low/high halves', () {
      final s = asicRelativeShares(
        delta: 1, theta: 1, alphaLow: 1, alphaHigh: 1,
        betaLow: 1, betaHigh: 1, gammaLow: 1, gammaHigh: 1,
      );
      expect(s['alpha'], closeTo(0.25, 1e-9));
      expect(s.values.fold<double>(0, (a, c) => a + c), closeTo(1, 1e-9));
    });

    test('all-zero ASIC input is zeros, not NaN', () {
      final s = asicRelativeShares(
        delta: 0, theta: 0, alphaLow: 0, alphaHigh: 0,
        betaLow: 0, betaHigh: 0, gammaLow: 0, gammaHigh: 0,
      );
      expect(s.values.every((v) => v == 0), isTrue);
    });

    test('own shares drop SMR and renormalise the rest', () {
      final s = ownRelativeShares({
        'delta': 1, 'theta': 1, 'alpha': 2, 'smr': 100, 'beta': 4, 'gamma': 2,
      });
      expect(s.containsKey('smr'), isFalse);
      expect(s['alpha'], closeTo(0.2, 1e-9));
      expect(s.values.fold<double>(0, (a, c) => a + c), closeTo(1, 1e-9));
    });
  });
}
