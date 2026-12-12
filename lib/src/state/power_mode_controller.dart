import 'package:flutter/foundation.dart';

import '../eeg/band_power.dart';
import '../eeg/eeg_data.dart';
import '../eeg/power_mode.dart';
import '../eeg/power_source.dart';
import 'settings_store.dart';

/// Mantiene el modo de potencia activo y su línea base, y resuelve cada lectura
/// de EEG al par 0-100 que consume el juego.
///
/// Es el único punto que sabe si el número viene de eSense o de las bandas: los
/// juegos solo llaman a [resolve]. Persistencia en `settings.json` (idioma,
/// modo y línea base comparten fichero con read-merge-write).
class PowerModeController extends ChangeNotifier {
  PowerModeController({
    SettingsStore? store,
    BandBaseline? baseline,
    EegPowerMode mode = EegPowerMode.esense,
  })  : _store = store ?? SettingsStore(),
        baseline = baseline ?? BandBaseline(),
        _mode = mode {
    _resolver = EegPowerResolver(baseline: this.baseline, mode: mode);
    _baselineWasReady = this.baseline.isReady;
  }

  static const modeKey = 'powerMode';
  static const baselineKey = 'powerBaseline';

  final SettingsStore _store;
  BandBaseline baseline;
  late final EegPowerResolver _resolver;

  EegPowerMode _mode;
  bool _loaded = false;
  bool _baselineWasReady = false;

  EegPowerMode get mode => _mode;

  /// `true` cuando ya se intentó leer `settings.json` (la UI puede esperar).
  bool get loaded => _loaded;

  EegPowerResolver get resolver => _resolver;

  /// Resuelve una lectura y, si la línea base acaba de completarse, la guarda.
  EegPower resolve(EegData eeg) {
    final power = _resolver.resolve(eeg);
    if (!_baselineWasReady && baseline.isReady) {
      _baselineWasReady = true;
      // No se await: el frame no puede esperar al disco.
      _persistBaseline();
    }
    return power;
  }

  Future<void> load() async {
    try {
      final data = await _store.readAll();
      _mode = EegPowerMode.fromId(data[modeKey]);
      _resolver.mode = _mode;
      final raw = data[baselineKey];
      if (raw is Map) {
        baseline = BandBaseline.fromJson(raw.cast<String, dynamic>());
        _resolver.baseline = baseline;
      }
    } catch (_) {
      // Sin ajustes legibles: valores por defecto de la sesión.
    }
    _baselineWasReady = baseline.isReady;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setMode(EegPowerMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    _resolver.mode = mode;
    // Cambiar de fuente invalida la calibración de la otra: la línea base de
    // bandas se recalcula al volver, para no arrastrar una sesión vieja.
    if (mode == EegPowerMode.bands) {
      baseline.reset();
      _baselineWasReady = false;
      await _store.remove(baselineKey);
    }
    notifyListeners();
    await _store.set(modeKey, mode.id);
  }

  /// Vuelve a calibrar: 20 s desde cero.
  Future<void> recalibrate() async {
    baseline.reset();
    _baselineWasReady = false;
    notifyListeners();
    await _store.remove(baselineKey);
  }

  Future<void> _persistBaseline() async {
    await _store.set(baselineKey, baseline.toJson());
    notifyListeners();
  }
}
