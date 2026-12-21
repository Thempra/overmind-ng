# Session data format

Overmind records a session **locally** and writes open, plain-text files. No
network, no account: the files stay in the app documents directory under
`overmind-sessions/session-<UTC timestamp>/`.

Format version: `1` (`formatVersion` in `session.json`).

## Files

| File | When | Content |
| --- | --- | --- |
| `session.json` | always | metadata, field dictionary, counts, and the 1 Hz records |
| `bands.csv` | always | one row per 1 Hz reading (the values shown by the UI) |
| `events.csv` | always | labelled markers (and future device/quality events) |
| `raw.csv` | only when RAW was captured | `0x80` samples at 512 Hz |

Implementations: `lib/src/data/session_export.dart` (`SessionExport`,
`SessionRecorder`); example output in `docs/science/example-session/`, kept in
sync with the serialiser by `test/session_export_test.dart`.

## Time

* `t_ms` — milliseconds since session start on a **monotonic** clock
  (`Stopwatch`). It is never affected by wall-clock changes.
* `session.json` carries `startedAt` / `endedAt` in ISO-8601 UTC. Wall-clock
  time of any row is `startedAt + t_ms`.
* `events.csv` also stores that UTC instant directly in `utc_iso`.

## `bands.csv`

Columns: `t_ms,poor_signal,attention,meditation,delta,theta,alpha_low,alpha_high,beta_low,beta_high,gamma_low,gamma_high`.

* `poor_signal` — ThinkGear `POOR_SIGNAL` 0-200 (0 = good contact, 200 = no
  contact). Raw chip value, not a percentage.
* `attention` / `meditation` — the resolved 0-100 pair for the active power
  mode: eSense (`0x04`/`0x05`) in eSense mode, or the baseline-relative scores
  in band mode (`ENG = β/(α+θ)`, `CAL = (α+θ)/β`, see
  `lib/src/eeg/band_power.dart`).
* `delta` … `gamma_high` — raw **ASIC** (`0x83`) band powers. Arbitrary units:
  NeuroSky does not document the chip gain, so these numbers are only
  comparable within the same headset. `rawDelta` etc. in `EegData`.
* Units are not physical; do not report them as µV².

## `raw.csv`

Columns: `t_ms,raw,seq`.

* `raw` — signed 16-bit `RAW_WAVE` (`0x80`) exactly as sent by the ASIC,
  nominal 512 Hz, range about −2048..2047. See `docs/notes/raw-wave.md`.
* `seq` — 0-based index inside the exported window. Gaps in `seq` versus
  `t_ms` indicate BLE loss; `RawWaveBuffer.estimatedDropped()` estimates it.

## `events.csv`

Columns: `t_ms,utc_iso,type,label,source`.

* `type` — stable id from `EegEventType` (`lib/src/eeg/eeg_event.dart`):
  `marker`, `blink`, `signal_lost`, `signal_restored`, `calibration_start`,
  `calibration_end`, `mode_change`, `game_start`, `game_end`.
* `label` — free text, typically `eyes closed`, `rest`, `math`, `task`; for
  `blink` it is the blink strength (0–100).
* `source` — `manual`, `game`, `device`, `quality`.

Events come from one shared `EegEventLog` on a single monotonic clock:
manual markers and mode changes are added by the UI, `blink` /
`signal_lost` / `signal_restored` by `EegEventObserver` attached to each
device, and `calibration_start` / `calibration_end` / `game_start` /
`game_end` by the game session. `t_ms` is the event's monotonic time minus
the session start; `utc_iso` is `startedAt + t_ms` so both clocks in the
file stay consistent. Same type+label within a debounce gap (250 ms for
blinks, 500 ms for signal state) is recorded once.

CSV quoting follows RFC 4180 (fields containing comma, quote or newline are
wrapped in `"` with embedded `"` doubled).

## `session.json`

Top-level keys: `formatVersion`, `appVersion`, `platform`, `headset`,
`locale`, `timezoneOffsetMinutes`, `subjectPseudonym`, `startedAt`, `endedAt`,
`powerMode`, `meanPoorSignal`, `baselineSamples`, `acceptedEpochs`,
`rejectedEpochs`, `confidence` (0..1, null in eSense), `rawSampleCount`,
`rawRateHz`, `rawDropped`, `fields` (per-column dictionary, above),
`counts`, `records`, `markers`.

Privacy: the subject is a **pseudonym** chosen by the user; the headset is
identified by its advertised name only — never by MAC address — and there are
no account identifiers, IPs or device serial numbers. Nothing is uploaded.

## Planned (not implemented)

* BrainVision / EDF export so MNE, braindecode and neox-ai read the session
  directly.
* Own spectral pipeline bands (welch PSD) alongside the ASIC ones.
* Per-file share (Android SAF / share sheet) — today the files are simply in
  the app documents directory.
