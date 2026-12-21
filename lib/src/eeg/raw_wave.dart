import 'dart:collection';

/// A single RAW_WAVE sample (`0x80`) with the monotonic time it was received.
class RawSample {
  const RawSample(this.tUs, this.value);

  /// Microseconds since the raw buffer was created (monotonic, not wall-clock).
  final int tUs;

  /// Signed 16-bit RAW value as sent by the ThinkGear ASIC.
  final int value;

  @override
  String toString() => 'RawSample($tUs us, $value)';
}

/// Ring buffer of RAW_WAVE samples, decoupled from the UI.
///
/// The ThinkGear ASIC emits RAW samples at **512 Hz** (~1.95 ms apart). Calling
/// `notifyListeners` per sample would rebuild the whole widget tree 512 times a
/// second, so [RawWaveBuffer] is a plain data structure: transports push samples
/// into it and consumers (export, PSD, tests) read snapshots when they want.
///
/// Timestamps are taken on the **monotonic** clock (`Stopwatch`) so they do not
/// jump if the wall clock is adjusted; session code keeps a wall-clock anchor
/// separately when exporting.
class RawWaveBuffer {
  RawWaveBuffer({this.capacity = 4096, Stopwatch? clock})
      : _clock = clock ?? (Stopwatch()..start());

  /// Maximum number of samples retained (default 4096 ≈ 8 s at 512 Hz).
  final int capacity;

  final Stopwatch _clock;
  final ListQueue<RawSample> _samples = ListQueue<RawSample>();

  int _seq = 0;
  int? _lastValue;
  int? _lastTUs;
  double _meanIntervalUs = 0;

  /// Total samples ever pushed (not just the ones still buffered).
  int get seq => _seq;

  /// Last sample pushed, or null if none yet.
  int? get lastValue => _lastValue;

  /// Number of samples currently in the ring buffer.
  int get length => _samples.length;

  bool get isEmpty => _samples.isEmpty;

  /// Estimated sample rate in Hz from the measured mean interval, or null if
  /// fewer than two samples have been received. The nominal rate is 512 Hz;
  /// this is a *measurement* (jitter and BLE losses included).
  double? get estimatedRateHz {
    if (_meanIntervalUs <= 0) return null;
    return 1e6 / _meanIntervalUs;
  }

  /// Mean interval between consecutive samples (microseconds), 0 if unknown.
  double get meanIntervalUs => _meanIntervalUs;

  /// Appends one sample stamped at the current monotonic time.
  void add(int value) {
    final t = _clock.elapsedMicroseconds;
    if (_lastTUs != null) {
      final dt = t - _lastTUs!;
      if (dt > 0) {
        // Exponential smoothing (alpha 1/64) so a single BLE stall does not
        // dominate the rate estimate, while a wrong order of magnitude (e.g.
        // 1 Hz instead of 512 Hz) converges in a few samples.
        _meanIntervalUs = _meanIntervalUs == 0
            ? dt.toDouble()
            : _meanIntervalUs + (dt - _meanIntervalUs) / 64;
      }
    }
    _lastTUs = t;
    _lastValue = value;
    _seq++;
    _samples.addLast(RawSample(t, value));
    while (_samples.length > capacity) {
      _samples.removeFirst();
    }
  }

  void addAll(Iterable<int> values) {
    for (final v in values) {
      add(v);
    }
  }

  /// Copy of the buffered samples, oldest first.
  List<RawSample> snapshot() => List<RawSample>.of(_samples);

  /// Signed values only, oldest first.
  List<int> values() => [for (final s in _samples) s.value];

  /// Estimated lost samples between the first and last buffered sample,
  /// assuming [estimatedRateHz]. 0 when unknown. Useful to report BLE loss.
  int estimatedDropped() {
    final rate = estimatedRateHz;
    if (rate == null || _samples.length < 2) return 0;
    final spanUs = _samples.last.tUs - _samples.first.tUs;
    final expected = (spanUs / 1e6 * rate).round() + 1;
    final missing = expected - _samples.length;
    return missing > 0 ? missing : 0;
  }

  void clear() {
    _samples.clear();
    _seq = 0;
    _lastValue = null;
    _lastTUs = null;
    _meanIntervalUs = 0;
  }
}
