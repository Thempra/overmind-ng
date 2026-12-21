# Own spectral pipeline

Overmind's own band-power pipeline computes the same kind of numbers as the
ThinkGear ASIC (`0x83`) but from `RAW_WAVE` (`0x80`) with published choices, so
it can be compared to the ASIC and to the literature.

Code: `lib/src/eeg/spectrum.dart` (`ownBands`), agreement statistics in
`lib/src/eeg/spectrum_compare.dart`, UI in
`lib/src/screens/spectral_compare_screen.dart`.

## Pipeline

1. **Detrend** — subtract the mean of the window.
2. **Notch** — 2nd-order IIR (RBJ cookbook, Q = 30) at 50 or 60 Hz (setting
   `lineHz`; 0 disables it). Removes mains hum without touching alpha/beta.
3. **Band-pass** — 0.5–45 Hz, 2nd-order Butterworth high-pass + low-pass
   biquads (Q = 1/√2). Drift and the high-frequency tail are rejected.
4. **Welch** — Hann window (periodic), 2 s epochs (1024 bins at 512 Hz,
   resolution 0.5 Hz), 50 % overlap, PSD averaged over all complete epochs in
   the sliding window. Window is normalised by `sum(w²)`, so a sine of
   amplitude *A* produces a peak of *A²/2* at its bin.
5. **Band integration** — trapezoid over bins whose centre falls in
   `[low, high)`.

Bands (Hz): delta 0.5–4, theta 4–8, alpha 8–12, SMR 12–15, beta 15–30,
gamma 30–45.

Runtime window in the app: the last **4 s** of RAW, recomputed once per
second (4 epochs, 3 used with 50 % overlap). The screen flags a session as
usable only once at least one full epoch is available
(`hasEnoughData` → 1024 samples).

Cost: measured in `test/spectrum_test.dart`-style bench: ~0.9 ms per call on
a desktop VM for 4 s of 512 Hz data (detrend + notch + band-pass + Welch +
integration). That is well below the 1 s tick, so it runs on the UI isolate
without jank; a background isolate is not needed unless the app moves to
continuous per-sample processing.

## ASIC vs own

Only **relative** band shares are comparable (the ASIC gain is
undocumented). `spectrum_compare.dart` maps the 8 ASIC bands onto the own
ones by summing alpha/beta/gamma low+high halves (SMR is not compared) and
computes per band:

* Pearson `r` over time.
* Bland–Altman on `log10(own / ASIC)`: `bias` and 95 % limits of agreement
  `bias ± 1.96 sd`. Bias is in decades (0.3 = factor 2).

The comparison screen has three views: ASIC, own, both. eSense remains the
default power source; nothing here changes the game.

## References

* Welch, P. D. (1967). The use of fast Fourier transform for the estimation
  of power spectra. *IEEE Trans. Audio Electroacoust.* 15(2), 70–73.
* Bland, J. M., & Altman, D. G. (1986). Statistical methods for assessing
  agreement between two methods of clinical measurement. *The Lancet*
  327(8476), 307–310.
* Hann window / biquad coefficients: RBJ Audio EQ Cookbook (public).
* NeuroSky, *ThinkGear Serial Stream Guide* — packet `0x83` as used in
  `docs/foundation/trd.md`.

## Known limits

* Absolute units are arbitrary; do not report µV².
* Blinks are not removed: a blink is a huge low-frequency transient and will
  dominate delta for several seconds (see issue #5 for epoch rejection).
* 2 s epochs → 0.5 Hz resolution; a 10 Hz sine lands within ±0.1 Hz of its
  bin in tests, but two nearby peaks within 0.5 Hz merge.
* Gamma 30–45 Hz is near the edge of the band-pass; absolute gamma values
  carry filter roll-off.
