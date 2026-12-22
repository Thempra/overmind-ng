# Overmind NG

> 🌐 **Try it → [thempra.github.io/overmind-ng](https://thempra.github.io/overmind-ng/)**
> (EN / ES)

[![neox-ai listed](https://neox-ai.com/badges/repos/Thempra/overmind-ng.svg)](https://neox-ai.com/repos/Thempra/overmind-ng/?utm_source=github&utm_medium=badge&utm_campaign=project_card)

Next-generation version of the Android project **overmind-android** (NeuroSky/MindWave EEG),
rewritten in **Flutter**.
Runs on **Android**, **iOS** and **Linux desktop**, with a **BLE** stack for the EEG and
**FLAME** as the game's graphics engine.

## What it is

Overmind is a mind-controlled "tug-of-war" game.
Two users, each wearing an EEG headset (NeuroSky MindWave Mobile 2),
dispute a central power bar that moves according to the difference in
**(attention + meditation)**. Whoever pushes the bar off their side wins.

It also includes two real-time analyzers:
- **Attention / Meditation** (line chart)
- **Wave levels** (signal, attention, meditation and 8 EEG band bars:
  delta, theta, high/low alpha, high/low beta, high/low gamma)

## Mapping of the original project

| Original (Android, Java) | Port (Flutter) |
|---|---|
| `MainActivity` | `lib/src/screens/home_screen.dart` + `EegStore` |
| `AndroMindLib` (classic SPP Bluetooth) | `lib/src/ble/neurosky_ble.dart` (BLE) |
| Rigid 36-byte parsing | `lib/src/eeg/thinkgear_parser.dart` (real ThinkGear protocol) |
| `Eeg` | `lib/src/eeg/eeg_data.dart` |
| `DataAnalyzer` (AndroidPlot) | `lib/src/screens/data_analyzer_screen.dart` (fl_chart) |
| `LevelsMind` + `WavesIndexFormat` | `lib/src/screens/levels_mind_screen.dart` (fl_chart) |
| `SimpleGame` / `GameLayer` / `GameOverLayer` (Cocos2D) | `lib/src/game/battle_game.dart` + `game_screen.dart` (FLAME) |
| `res/raw/*.wav` and `assets/*.png` | `assets/audio/` and `assets/images/` |

## Stack

- **Flutter** (Android, iOS, Linux desktop)
- **FLAME 1.x** — game engine (sprites, simple physics, game-over overlay)
- **flutter_blue_plus** — BLE stack (scanning, connection and EEG stream reading)
- **audioplayers** — sound effects (shooting)
- **fl_chart** — analyzer charts
- **provider** — state management

## Engineering notes

- The original used **classic Bluetooth RFCOMM/SPP** with fragile parsing of
  fixed offsets over a 36-byte frame. The port uses **BLE** (MindWave
  Mobile 2) and a **state-machine parser** for the real *ThinkGear* protocol
  (`AA AA PLENGTH payload checksum`), which is essential because BLE delivers
  data in fragmented notifications. Covered by unit tests.
- On **desktop Linux** (or without hardware) there is a **demo mode** (`SimulatedMindSource`)
  that generates plausible EEG values through a random walk, so you can test
  everything (analysis and the 2-player game) without a headset. The demo keeps
  two latent states (engagement / calm) and derives **both** eSense and the
  band powers from them, so the band mode is testable without hardware.
- **Two power sources**, switchable in *Settings → Signal source* and persisted:
  - **eSense** (default) — the `attention`/`meditation` pair the NeuroSky ASIC
    computes for you. Opaque, but it works with any firmware.
  - **Raw band powers** — `ENG = β/(α+θ)` (Pope, NASA Langley 1995) and its
    mirror `CAL = (α+θ)/β`, computed from the 8 bands of packet `0x83`,
    log-transformed and normalised per session against a 20-sample baseline
    (median + MAD, then frozen). The HUD shows `ENG/CAL` and the calibration
    progress instead of `ATN/MDT`.
  Both modes feed the same 0-100 contract, so every game works unchanged.
  Details and formulas: [TRD §6](docs/foundation/trd.md).
- **Multiple headsets over BLE**: the ThinkGear payload is parsed in a state
  machine and every capture inside a single notification is applied
  (`ThinkGearCaptureSink`). Android also gets `ConnectionPriority.high` after
  service discovery. See [docs/notes/ble-multiheadset.md](docs/notes/ble-multiheadset.md).

## Permissions

- **Android**: `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT` and
  `ACCESS_FINE_LOCATION` (≤ SDK 30) permissions in `AndroidManifest.xml`.
- **iOS**: `NSBluetoothAlwaysUsageDescription` in `Info.plist`.

## How to run

```bash
flutter pub get
# Linux desktop (demo mode / with BLE adapter if present)
flutter run -d linux
# Android / iOS
flutter run
```

## Tests

```bash
flutter test        # ThinkGear parser + model + store
flutter analyze
```

## Structure

```
lib/
  main.dart
  src/
    eeg/      eeg_data.dart, thinkgear_parser.dart, thinkgear_capture_sink.dart,
              band_power.dart, power_mode.dart, power_source.dart
    ble/      mind_source.dart (abstraction), simulated_source, neurosky_ble,
              spp_mind_source
    state/    eeg_store.dart, settings_store, power_mode_controller
    screens/  home_screen, data_analyzer_screen, levels_mind_screen, game_screen
    game/     battle_game.dart (FLAME)
assets/
  images/     original sprites and backgrounds
  audio/      pew_pew_lei.wav
```

## Docs

- [docs/foundation/](docs/foundation/README.md) — PRD, TRD, flow, design brief, backend schema, plan de implementación (single source of truth).
- [docs/DISENO_JUEGOS.md](docs/DISENO_JUEGOS.md) — diseño de juego de la plataforma mental.
- [docs/notes/ble-multiheadset.md](docs/notes/ble-multiheadset.md) — dos cascos por BLE: qué se arregló y qué depende del firmware.
- [docs/notes/raw-wave.md](docs/notes/raw-wave.md) — RAW_WAVE (0x80, 512 Hz): formato, ring buffer y qué falta medir en hardware.
- [docs/science/](docs/science/roadmap.md) — en inglés: roadmap científico, pipeline espectral, calidad de señal, formato de sesión y benchmarks (golden sessions sintéticas).

## License

Split by component — see [LICENSES.md](LICENSES.md):

- App code (`lib/`, `test/`, `tool/`, `android/`, `linux/`): **GPL-3.0-or-later** (`LICENSE`)
- ThinkGear parser & BLE transports (`lib/src/eeg/thinkgear_parser.dart`,
  `lib/src/ble/`): **MIT** (`LICENSE-MIT`)
- Documentation (`docs/`, `README.md`): **CC BY-SA 4.0** (`LICENSE-DOCS`)
- Art and audio (`assets/`, excluding the legacy third-party images listed in
  [LICENSES.md](LICENSES.md)): **CC0 1.0** (`LICENSE-ART`)

## Citing

See [CITATION.cff](CITATION.cff).

## neox-ai

The project is listed in the [neox-ai](https://neox-ai.com/repos/Thempra/overmind-ng/)
BCI hub through its author card (`repos/cards/Thempra/overmind-ng.md` in
`neowalter/neoxai`). `.neox-ai.yml` at the root lists the GitHub logins allowed
to edit that card (the `Thempra` organisation is not a user login). The EDF+
export follows the naming and channel choices that MNE and braindecode expect,
so a session can be read by the tools listed there.
