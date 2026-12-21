# RAW_WAVE capture (0x80)

The ThinkGear ASIC (TGAM1/TGAM/TGAM2) emits the unfiltered electrode signal at
**512 Hz** (~1.95 ms per sample) as the `0x80` data value:

```
[0x80][0x02][hi][lo]
```

* `0x02` is the length of the value in bytes.
* `hi`/`lo` form a **signed 16-bit big-endian** integer (two's complement).
  The referenced range for the ASIC is about −2048..2047; third-party modules
  document 0..1023 "approximately". Both are compatible with the parsing.
* The value is the raw electrode signal (3–100 Hz band on the vendor module).

Unlike eSense (`0x04`/`0x05`) and ASIC band powers (`0x83`), which arrive at
~1 Hz, RAW packets arrive continuously and make up almost all the BLE traffic.
The packet also usually carries `0x02` POOR_SIGNAL.

## How Overmind handles it

* `ThinkGearParser` decodes every `0x80` value in a packet into
  `MindWaveCapture.rawSamples` (and the first one in `rawWave`).
  `MindWaveCapture.hasFrameData` is `false` for a RAW-only packet.
* `EegData.rawWaveBuffer` (`RawWaveBuffer`) is a ring buffer of
  `(tUs, value)` stamped with the **monotonic** clock (`Stopwatch`). Real
  transports (BLE and SPP) enable it on connect; the simulator does not.
* `ThinkGearCaptureSink.feed` pushes RAW samples into the buffer **without**
  calling `notifyListeners` and without counting the packet as an applied
  frame capture. This matters: a 512 Hz rebuild of the widget tree would
  starve the game and the BLE stream. The buffer is read on demand (export,
  PSD, quality).
* `RawWaveBuffer` estimates the mean interval and sample rate from the
  monotonic timestamps (`estimatedRateHz`) and reports `estimatedDropped()` for
  the buffered window, which is the number to check when measuring BLE loss.

## Pending hardware verification

* Whether MindWave Mobile 2 over **BLE** sends `0x80` by default or needs an
  enable command written to a writable characteristic. `NeuroSkyBle` only
  subscribes to `notify` characteristics; no command is written today.
  (Over SPP/TGAM1 raw output is on by default; TGEM is off.)
* Measured rate, jitter and loss percentage on real hardware.
* Actual amplitude range on a MindWave Mobile 2.

These are tracked in issue #1 ("Capture RAW_WAVE (0x80) at 512 Hz").
