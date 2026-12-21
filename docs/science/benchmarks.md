# Benchmarks and golden sessions

A deterministic test bench so refactors of the spectral pipeline and the
baseline are checked against numbers that do not depend on the machine, the
seed or the wall clock (issue #8).

## Reproduce

```sh
dart run tool/bench.dart              # human-readable table
dart run tool/bench.dart --json       # machine-readable report
dart run tool/bench.dart --write-golden
flutter test test/golden_test.dart    # CI gate on the stored goldens
```

Measurements below were taken on 2026-12-21 with Flutter 3.47.0 / Dart 3.13.0,
4 vCPU (QEMU Virtual CPU 2.5+), Linux 6.1.0-51-amd64, JIT (`dart run`), median
of 15 runs after 3 warm-ups. Numbers on a phone (AOT, ARM) will differ; the
*errors* are arithmetic and do not.

## Generator (`lib/src/eeg/synth_signal.dart`)

`SynthSpec` describes a recording as:

* oscillators (`hz`, `amp`, `phase`) — a sine of amplitude `A` contributes
  exactly `A²/2` of power to the bin at `hz`;
* a slow raised-cosine drift (sub-delta ramp);
* 1/f ("pink") noise via Voss–McCartney over six octaves;
* uniform white noise scaled to a given RMS;
* blinks: positive Gaussian bumps (`amp`, `atSeconds`, `widthSeconds`);
* mains line noise at 50 or 60 Hz (`lineAmp`).

Everything comes from one `Random(seed)`, so `synthesize(spec)` is
bit-identical across runs. `SynthSpec.analyticalBandPowers` and
`analyticalShares` give the expected answer from the oscillators alone
(`A²/2` per band, sum normalised) — that is the reference the pipeline is
scored against, and the closest offline stand-in for a "perfect ASIC with known
band edges".

## Golden sessions (`test/golden/*.json`)

| Name | Content | Tolerance |
| --- | --- | --- |
| `alpha_rest` | 10 Hz alpha 20, theta 6, beta 5; clean | 20 % |
| `beta_engaged` | 20 Hz beta 20, alpha 6, theta 4; clean | 20 % |
| `resting_realistic` | alpha rest + drift 20 + pink 6 + white 4 + 50 Hz mains 10 | 85 % |
| `blink_artefact` | alpha rest + 300-unit blink at t = 4 s | 500 % |

Each file stores the full spec and the expected analytical powers, so it can
be regenerated and extended independently of the bench code. `test/golden_test.dart`
regenerates each input, checks the band error against the stored tolerance and
asserts bit-identical determinism.

`resting_realistic` is deliberately loose: with noise the *absolute* band
powers include the noise floor, which is not in the analytic `A²/2` reference.
`blink_artefact` shows the expected failure of a naive absolute comparison:
the blink dominates delta, and the epoch screen (issue #5) is what keeps such
epochs out of the baseline.

## Results

```
Golden sessions (band error vs analytic oscillator powers):
  alpha_rest         max 3.5%  (tol 20%)  OK  [theta 0.0%, alpha 0.2%, beta 3.5%]
  beta_engaged       max 3.5%  (tol 20%)  OK  [theta 0.0%, alpha 0.2%, beta 3.5%]
  resting_realistic  max 69.4% (tol 85%)  OK  [theta 46.5%, alpha 8.0%, beta 69.4%]
  blink_artefact     max 1.9%  (tol 500%) OK  [theta 1.9%, alpha 0.2%]

Share correlation across 20 seeds (own vs analytic): 0.99974
ownBands(4 s @ 512 Hz) median: 779 µs
```

| Metric | Value | Notes |
| --- | --- | --- |
| Band error, clean tones | 0.0–3.5 % | discrete bin + integration edge error |
| Band error, noisy realistic | ≤ 69.4 % | noise floor inside the bands |
| Relative-share correlation (20 seeds) | r = 0.99974 | random mixes of theta/alpha/beta |
| `ownBands`, 4 s @ 512 Hz | ~0.8 ms (JSON run: 779 µs; earlier 0.92 ms) | single core, JIT; fits a 1 Hz tick with > 1000× slack |

The correlation is computed over three bands × 20 seeds with amplitudes that
cross between subjects, which is the same quantity the ASIC-vs-own compare
screen reports live (issue #3). The bench cannot call the ThinkGear ASIC, so
the reference is the analytic share; a hardware capture is the next step to
compare the ASIC's own numbers against both.

## CI

`.forgejo/workflows/tests.yml` runs `flutter test` (which includes the golden
and threshold regressions) and then `dart run tool/bench.dart` so the table is
printed in every build log. The gates enforced by the tests are:

* every golden session inside its stored tolerance;
* relative-share correlation across seeds > 0.99;
* one `ownBands` call over 4 s well under 20 ms.

## Related

* `docs/science/spectral-pipeline.md` — the pipeline being benchmarked.
* `docs/science/signal-quality.md` — epoch screening that keeps blinks out of
  the baseline.
* Issues #1 (RAW_WAVE), #3 (own pipeline), #5 (quality).
