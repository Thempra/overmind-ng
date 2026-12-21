# Signal quality and baseline confidence

Overmind's band mode (`EegPowerMode.bands`) learns a personal baseline from the
first `BandBaseline.target` (20) good epochs, then freezes it and scores
engagement `β/(α+θ)` and relaxation `(α+θ)/β` against it. A baseline built from
bad epochs is worse than no baseline, so every epoch is screened before it is
allowed to contribute (issue #5).

## Epoch screening (`EpochQuality`)

Each 1 Hz sample is passed through `BandBaseline.evaluate` before `add`:

| Rejection id | Rule | Why |
| --- | --- | --- |
| `ok` | accepted | — |
| `no_signal` | `BandPowers.hasSignal == false` | no contact or no `0x83` packet |
| `invalid_band` | any aggregated band ≤ 0, or a ratio ≤ 0 | unusable band packet |
| `poor_contact` | `poorSignal > 30` (`kSignalGoodMax`) | electrode quality too low |
| `artefact` | `delta / total > 0.85` | blink or movement: delta spikes ~10× |
| `outlier` | `|log(ratio) − median| > 4·MAD` (after 4 accepted epochs) | robust outlier vs. running reference |

The screen is deterministic (no randomness, no I/O) so it can run in the 1 Hz
UI tick and be unit-tested. Thresholds are constructor parameters of
`EpochQuality`; defaults are the ones above.

`evaluate` also returns a `0..1` quality `score` for display (contact weighted
0.6, band balance 0.4). Accept/reject is decided by the rejection reason, not
the score.

## Counters and reporting

`BandBaseline` keeps `accepted`, `rejected`, `offered` (`accepted + rejected`)
and `rejectionCounts` per reason. They are persisted in `settings.json` with
the baseline and copied into `session.json`:

```json
"baselineSamples": 20,
"acceptedEpochs": 20,
"rejectedEpochs": 3,
"confidence": 0.87
```

`rejectedEpochs / (acceptedEpochs + rejectedEpochs)` is the share of unusable
epochs during calibration. A high share means the subject was blinking or the
electrode was loose; the session is still exportable, but the score should be
read with that in mind.

## Uncertainty (`bootstrapMedianCI`)

The score is a sigmoid of the log-ratio's z-score against the baseline median
and MAD. The MEDIAN itself is uncertain, so `BandBaseline.engagementCI` and
`relaxCI` compute a 95 % bootstrap confidence interval of the median (400
resamples, fixed seed `20261221`, percentile method). Because the seed is
fixed the interval is reproducible — a test can assert exact values.

`BandBaseline.confidence` maps the engagement CI half-width to `0..1`:

```
confidence = clamp(1 - halfWidth / 1.0, 0, 1)
```

One decade of half-width (a factor of 10) is confidence 0; a narrow interval
(< 0.1 decade) is confidence ≥ 0.9. Confidence is `null` until the baseline is
ready (fewer than 3 accepted epochs).

## UI contract: never a silent 50/50

While calibrating, `EegPower.calibrating` is `true`, `attention`/`meditation`
are the neutral 50, and `confidence` is `null`. Consumers must show that state:

- Settings, power-source row: `Calibrando 4/20 · 2 épocas descartadas`
  (then `Línea base lista · Confianza 87 %`).
- Device chip: bands mode shows `Bandas crudas · Calibrando 4/20` instead of
  numbers; ready with `confidence < 0.5` prefixes the values with `~`.
- `EegPower.unavailable` is reported when there is no contact: no score.

`EegPower.rejectedEpochs` and `offeredEpochs` expose the counters to any
consumer that wants to show quality alongside the score.

## Regression tests

`test/epoch_quality_test.dart` covers, with synthetic data:

- each rejection reason and its stable string id;
- blinks (delta ×50) and slow drift injected around clean epochs: the dirty
  baseline rejects the blinks and scores a clean probe within 5 points of the
  clean baseline;
- counters add up to `offered`, survive `toJson`/`fromJson`, and clear on
  `reset`;
- `bootstrapMedianCI` determinism, bracketing, monotonicity in spread, and the
  `< 3` values case;
- the UI contract through `EegPowerResolver`: calibrating is flagged with
  counts, ready exposes confidence and leaves 50/50, no contact is unavailable.

`test/signal_monitor_test.dart` keeps the pause/resume regression: only absence
of packets for 2.5 s pauses, bad contact for 3 s only warns.
