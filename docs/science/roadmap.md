# Scientific roadmap

Where Overmind's "portable neuroscience bench" stands and what comes next.
Derived from evaluating `neowalter/neoxai` (index of `models/`, `methods/`,
`datasets/` and cards) and `neox-ai.com` (hub of 600+ cards, device index,
Agent API), keeping the project's rule: **local-first, no cloud, no accounts**
— no raw EEG leaves the device, no account is needed to record or export.

Status legend: **done** (shipped with tests + docs), **partial**, **planned**,
**needs hardware**.

## What is done

| # | Capability | Where |
| --- | --- | --- |
| 1 | RAW_WAVE (`0x80`, 512 Hz) captured, parsed, ring-buffered | `lib/src/eeg/thinkgear_parser.dart`, `docs/notes/raw-wave.md`, issue #1 |
| 2 | Local export (CSV + JSON) with session metadata | `lib/src/data/session_export.dart`, `docs/science/data-format.md`, issue #2 |
| 3 | Own spectral pipeline (detrend, notch, band-pass, Welch, 6 bands) + ASIC-vs-own agreement | `lib/src/eeg/spectrum.dart`, `spectrum_compare.dart`, `docs/science/spectral-pipeline.md`, issue #3 |
| 4 | Event markers on a shared monotonic clock (manual, game, device, quality) | `lib/src/eeg/eeg_event.dart`, `docs/science/data-format.md`, issue #4 |
| 5 | Epoch screening, calibration counters (`n_used/n_total`), 95 % bootstrap CI, confidence in UI and `session.json` | `lib/src/eeg/band_power.dart`, `docs/science/signal-quality.md`, issue #5 |
| 6 | Per-component licences, `CITATION.cff`, test CI, corrected ThinkGear codes | `LICENSES.md`, `CITATION.cff`, `.forgejo/workflows/tests.yml`, issue #6 |
| 8 | Deterministic bench: synthetic generator, golden sessions, thresholds | `lib/src/eeg/synth_signal.dart`, `test/golden/`, `tool/bench.dart`, `docs/science/benchmarks.md`, issue #8 |

The result is a recording that is reproducible (fixed seeds, documented
pipeline), verifiable (golden sessions, quality counters, confidence) and
portable (CSV/JSON with the raw stream alongside both band-power sources).

## What is next

### 1. Publish on neox-ai (issue #7)

`.neox-ai.yml`, `repos/cards/Thempra/overmind-ng.md`, a MindWave Mobile 2 entry
(the device is absent from the hub's `/devices/` index) and a badge, via fork +
PR to `neowalter/neoxai`. Blocked only by the account's `pull` role on the
upstream repo, which is why the work goes through a fork.

### 2. Verify RAW_WAVE on hardware (issue #13, needs hardware)

The bench and the parser assume the TGAM1 emits `0x80` at 512 Hz over the
transport in use. Still to measure on a MindWave Mobile 2:

- whether `0x80` arrives already enabled over BLE or needs an explicit command;
- packet rate and drop behaviour over a long session;
- the 12-bit range and sign convention against a known input.

`docs/notes/raw-wave.md` is the place to record the measurements.

### 3. Interchange formats (issue #12) — done

EDF+ and BIDS-compatible naming so a session can be opened by the tools listed
in neox-ai's `methods/` and by Sleep/EEG software, without adding a network
dependency. Implemented in `lib/src/data/edf_export.dart`
(`sub-<pseudonym>_task-overmind_eeg.edf`, `EDF+C`, `EEG Fp1` + 1 Hz channels
+ `EDF Annotations`), written by `SessionExport.writeTo` next to the CSV/JSON
files; subset described in `docs/science/data-format.md`.

### 4. Methods and datasets to borrow from neox-ai (planned)

- `methods/` — standard preprocessing and PSD variants to compare against our
  Welch choices (window length, overlap, filter order) using the bench in #8.
- `datasets/` — reference recordings to validate band extraction and the
  artefact screen against labelled clean/noisy epochs.
- `models/` — later: export to an architecture-friendly layout once an EDF+
  writer exists.

### 5. Product follow-ups already tracked

- #10 — theme/asset cleanup and the remaining third-party art decisions.
- #11 — final app icon as a deterministic generator (`tool/gen_*.py`).

## Known gaps and risks

- No hardware capture yet: every number in `benchmarks.md` is synthetic.
- The ASIC-vs-own comparison in the bench uses the analytic oscillator powers
  as reference; a real ASIC capture is the next validation step.
- Third-party art from the legacy project is accepted only for local use; see
  #10 and `LICENSES.md`.
- NLnet GenAI v2.0 forbids generative-AI artefacts: art/icons come from
  deterministic in-repo generators only.

## Related documents

- `docs/science/spectral-pipeline.md` — the pipeline and its parameters.
- `docs/science/signal-quality.md` — epoch types, rejection rules, confidence.
- `docs/science/data-format.md` — the exported session layout.
- `docs/science/benchmarks.md` — synthetic bench, golden sessions, measured table.
