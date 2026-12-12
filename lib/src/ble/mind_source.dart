import 'dart:async';
import 'dart:math';

import '../eeg/eeg_data.dart';

/// Fuente de datos EEG. Puede ser un dispositivo BLE real (Android/iOS) o la
/// simulación (desktop Linux / demo).
abstract class MindSource {
  String get id;
  String get name;

  /// El objeto [EegData] que esta fuente muta con cada captura.
  EegData get eeg;

  /// Stream de datos EEG. Emite cuando hay datos nuevos.
  Stream<EegData> get stream;

  Future<void> connect();
  Future<void> disconnect();
}

/// Fuente simulada: genera valores EEG plausibles con un paseo aleatorio
/// suave, útil en desktop Linux (sin hardware BLE) y como modo demo.
/// Porta el "DEMO PLAY" comentado del original (getValueForDemoMode).
class SimulatedMindSource extends MindSource {
  SimulatedMindSource({this.slot = 0, this.seed})
      : _rng = Random(seed ?? DateTime.now().millisecondsSinceEpoch);

  final int slot;
  final int? seed;
  final Random _rng;
  final _controller = StreamController<EegData>.broadcast();
  Timer? _timer;
  /// Estado latente del que se derivan **a la vez** eSense y bandas, para que
  /// subir el engagement suba también el puntaje derivado del modo raw. Si las
  /// bandas se generaran por su cuenta, el modo "bandas crudas" sería ruido
  /// puro en escritorio (única plataforma donde se puede probar sin casco).
  double _engagement = 0.5;
  double _relax = 0.5;
  double _attention = 50;
  double _meditation = 50;
  bool _disposed = false;

  final _eeg = EegData(address: 'sim:0', name: 'Simulated Mind', slot: 0);

  @override
  String get id => 'sim:$slot';

  @override
  String get name => 'Simulated Mind';

  @override
  EegData get eeg => _eeg;

  @override
  Stream<EegData> get stream => _controller.stream;

  double _walk(double current, double min, double max, double step) {
    final delta = (_rng.nextDouble() - 0.5) * 2 * step;
    final next = (current + delta).clamp(min, max);
    return next;
  }

  @override
  Future<void> connect() async {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (_disposed) return;
      _engagement = _walk(_engagement, 0.05, 0.95, 0.12);
      // La calma se mueve más despacio: es el eje lento (alfa/teta) y así el
      // denominador del ratio no se come la señal de engagement.
      _relax = _walk(_relax, 0.05, 0.95, 0.05);

      // eSense derivado del estado latente (con algo de ruido para que no sea
      // una recta perfecta).
      _attention = (_walk(5 + 90 * _engagement, 5, 95, 4)).roundToDouble();
      _meditation = (_walk(5 + 90 * _relax, 5, 95, 4)).roundToDouble();

      // Bandas relativas coherentes: β manda con engagement, α+θ con relax.
      final noise = 1 + (_rng.nextDouble() - 0.5) * 0.25;
      final betaPct = _walk(8 + 80 * _engagement, 4, 94, 3) * noise;
      final alphaPct = _walk(22 + 38 * _relax, 6, 90, 3) * noise;
      final thetaPct = _walk(14 + 22 * _relax, 6, 80, 3) * noise;
      final deltaPct = _walk(30, 12, 70, 6) * noise;
      final gammaPct = _walk(8 + 30 * _engagement, 3, 60, 5) * noise;

      final lalpha = alphaPct * 0.6;
      final balpha = alphaPct * 0.4;
      final lbeta = betaPct * 0.65;
      final hbeta = betaPct * 0.35;
      final lgamma = gammaPct * 0.7;
      final hgamma = gammaPct * 0.3;

      // poorSignal casi siempre bueno, de vez en cuando malo.
      final poorSignal = _rng.nextDouble() < 0.05 ? 120 : 0;

      // Parpadeo simulado: ~1 cada 3-6 s, a veces doble.
      final blink = _rng.nextDouble() < 0.22 ? (40 + _rng.nextInt(60)) : 0;
      _eeg.applyCapture(
        signal: poorSignal,
        attention: _attention.round(),
        meditation: _meditation.round(),
        blinkStrength: blink,
        blinkDetected: blink > 60,
        // raw coherente con la vista: `bandPercent(raw) ≈ pct` y, sobre todo,
        // el raw CRECE con la potencia real (los ratios de BandPowers tienen
        // así el signo correcto).
        rawDelta: EegData.rawForPercent(deltaPct),
        rawTheta: EegData.rawForPercent(thetaPct),
        rawLowAlpha: EegData.rawForPercent(lalpha),
        rawHighAlpha: EegData.rawForPercent(balpha),
        rawLowBeta: EegData.rawForPercent(lbeta),
        rawHighBeta: EegData.rawForPercent(hbeta),
        rawLowGamma: EegData.rawForPercent(lgamma),
        rawHighGamma: EegData.rawForPercent(hgamma),
      );
      if (!_controller.isClosed) _controller.add(_eeg);
    });
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    disconnect();
    _controller.close();
  }
}
