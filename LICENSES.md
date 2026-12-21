# Licenses

Overmind NG is split by component because the parts have different reuse
needs: the ThinkGear parser and transports are useful to other BCI projects
(MIT), while the rest of the app is copyleft (GPL-3.0-or-later). To reuse an
MIT part in a closed project, take only the files listed below.

| Component | Files | License | File |
| --- | --- | --- | --- |
| Game/app code | `lib/` (except the MIT files below), `test/`, `tool/`, `android/`, `linux/`, `ci/` | GPL-3.0-or-later | `LICENSE` |
| ThinkGear parser & BLE/SPP transports | `lib/src/eeg/thinkgear_parser.dart`, `lib/src/eeg/thinkgear_capture_sink.dart`, `lib/src/eeg/raw_wave.dart`, `lib/src/ble/` | MIT | `LICENSE-MIT` |
| Documentation | `docs/`, `README.md`, `CITATION.cff` | CC BY-SA 4.0 | `LICENSE-DOCS` |
| Art and audio | `assets/` | CC0 1.0 | `LICENSE-ART` |

## Notes

* Code in `lib/src/eeg/thinkgear_parser.dart`, `thinkgear_capture_sink.dart`,
  `raw_wave.dart` and `lib/src/ble/` is Copyright (c) 2026 Thempra and offered
  under MIT. The GPL-3.0-or-later applies to the combined application.
* The protocol itself is NeuroSky's; the packet format was described in the
  public *ThinkGear Communications Protocol* guide and this implementation is
  an independent Dart reimplementation written from that description.
* The third-party images that shipped with early builds (`Elsa.png`,
  `Rumi.png`, `eva01.png`, `sachiel.png`, `game_background.jpg`,
  `game_background2.jpg`) are **not** covered by CC0 and are not relicensed
  here; they remain subject to their original rights and are slated for
  replacement by deterministic generated art.
* Licensing of the app is independent of any grant application; no external
  funder terms modify the licenses above.
