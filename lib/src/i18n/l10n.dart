import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';

import '../state/settings_store.dart';

/// Textos de la interfaz en español e inglés.
class AppStrings {
  const AppStrings._({
    required this.playerMode,
    required this.researcherMode,
    required this.settings,
    required this.bluetooth,
    required this.language,
    required this.comingSoon,
    required this.attentionMeditation,
    required this.waveLevels,
    required this.selectGame,
    required this.onePlayer,
    required this.twoPlayers,
    required this.demoMode,
    required this.onePlayerSub,
    required this.demoModeSub,
    required this.scanBle,
    required this.scanning,
    required this.bonded,
    required this.bondedLabel,
    required this.bondedFailed,
    required this.addDemo,
    required this.connected,
    required this.devices,
    required this.discovered,
    required this.connect,
    required this.connectFailed,
    required this.noDevices,
    required this.noDevicesHint,
    required this.noDevicesFound,
    required this.play,
    required this.pickPlayer,
    required this.pickTwo,
    required this.needTwoReal,
    required this.battle,
    required this.player,
    required this.leave,
    required this.rematch,
    required this.demo,
    required this.done,
    required this.gameMode,
    required this.device,
    required this.analysis,
    required this.mindLevels,
    required this.signal,
    required this.signalGood,
    required this.attention,
    required this.meditation,
    required this.lowAlpha,
    required this.highAlpha,
    required this.lowBeta,
    required this.highBeta,
    required this.lowGamma,
    required this.highGamma,
    required this.attShort,
    required this.medShort,
    required this.lowAlphaShort,
    required this.highAlphaShort,
    required this.lowBetaShort,
    required this.highBetaShort,
    required this.lowGammaShort,
    required this.highGammaShort,
    required this.signalOffline,
    required this.signalBadHint,
    required this.reconnecting,
    required this.reconnectingHint,
    required this.demoChip,
    required this.powerSource,
    required this.powerEsense,
    required this.powerBands,
    required this.recalibrate,
    required this.calibrating,
    required this.calibratingHint,
    required this.baselineReady,
    required this.powerFormula,
    required this.powerConfidence,
    required this.epochsDiscarded,
    required this.record,
    required this.recording,
    required this.stopRecord,
    required this.exportSession,
    required this.exportHint,
    required this.exportDone,
    required this.exportEmpty,
    required this.exportPrivacy,
    required this.spectralCompare,
    required this.spectralAsic,
    required this.spectralOwn,
    required this.spectralBoth,
    required this.spectralWindow,
    required this.spectralPeak,
    required this.spectralWaiting,
    required this.spectralBias,
    required this.spectralFootnote,
  });

  final String playerMode;
  final String researcherMode;
  final String settings;
  final String bluetooth;
  final String language;
  final String comingSoon;
  final String attentionMeditation;
  final String waveLevels;
  final String selectGame;
  final String onePlayer;
  final String twoPlayers;
  final String demoMode;
  final String onePlayerSub;
  final String demoModeSub;
  final String scanBle;
  final String scanning;
  final String bonded;
  final String bondedLabel;
  final String bondedFailed;
  final String addDemo;
  final String connected;
  final String devices;
  final String discovered;
  final String connect;
  final String connectFailed;
  final String noDevices;
  final String noDevicesHint;
  final String noDevicesFound;
  final String play;
  final String pickPlayer;
  final String pickTwo;
  final String needTwoReal;
  final String battle;
  final String player;
  final String leave;
  final String rematch;
  final String demo;
  final String done;

  /// Modo de juego (título de la pantalla de selección y entrada en Ajustes).
  final String gameMode;

  /// Nombre por defecto de un dispositivo EEG sin nombre asignado.
  final String device;

  /// Título del analizador de atención/meditación.
  final String analysis;

  /// Título de la pantalla de niveles de onda.
  final String mindLevels;

  /// Etiqueta de calidad de señal (0 = buena).
  final String signal;
  final String signalGood;

  /// Etiquetas del analizador (atención, meditación y bandas EEG).
  final String attention;
  final String meditation;
  final String lowAlpha;
  final String highAlpha;
  final String lowBeta;
  final String highBeta;
  final String lowGamma;
  final String highGamma;

  /// Versiones cortas para el eje X de la gráfica de barras.
  final String attShort;
  final String medShort;
  final String lowAlphaShort;
  final String highAlphaShort;
  final String lowBetaShort;
  final String highBetaShort;
  final String lowGammaShort;
  final String highGammaShort;

  /// Chip del HUD: electrodo sin contacto (poorSignal = 200).
  final String signalOffline;

  /// Banda de aviso: la señal es mala pero la partida sigue.
  final String signalBadHint;

  /// Overlay de pausa automática por ausencia de paquetes.
  final String reconnecting;
  final String reconnectingHint;

  /// Chip que marca un dispositivo simulado (no datos reales).
  final String demoChip;
  final String powerSource;
  final String powerEsense;
  final String powerBands;
  final String recalibrate;
  final String calibrating;
  final String calibratingHint;
  final String baselineReady;
  final String powerFormula;
  final String powerConfidence;
  final String epochsDiscarded;

  /// Local session recording / export (researcher mode).
  final String record;
  final String recording;
  final String stopRecord;
  final String exportSession;
  final String exportHint;
  final String exportDone;
  final String exportEmpty;
  final String exportPrivacy;

  /// Spectral pipeline comparison (ASIC vs own).
  final String spectralCompare;
  final String spectralAsic;
  final String spectralOwn;
  final String spectralBoth;
  final String spectralWindow;
  final String spectralPeak;
  final String spectralWaiting;
  final String spectralBias;
  final String spectralFootnote;

  static const es = AppStrings._(
    playerMode: 'Jugador',
    researcherMode: 'Investigador',
    settings: 'Ajustes',
    bluetooth: 'Bluetooth',
    language: 'Idioma',
    comingSoon: 'Próximamente',
    attentionMeditation: 'Atención / Meditación',
    waveLevels: 'Niveles de onda',
    selectGame: 'Elige un juego',
    onePlayer: '1 Jugador',
    twoPlayers: '2 Jugadores',
    demoMode: 'Modo demo',
    onePlayerSub: 'Vs. IA en modo demo',
    demoModeSub: 'Ver jugar a dos demo',
    scanBle: 'Escanear BLE',
    scanning: 'Escaneando…',
    bonded: 'Vinculados',
    bondedLabel: 'Vinculado',
    bondedFailed: 'No se pudieron cargar los vinculados',
    addDemo: 'Añadir demo',
    connected: 'Conectados',
    devices: 'Dispositivos',
    discovered: 'Dispositivos disponibles',
    connect: 'Conectar',
    connectFailed: 'No se pudo conectar',
    noDevices: 'No hay dispositivos conectados',
    noDevicesHint:
        'Conecta un EEG por Bluetooth en Ajustes o usa el modo demo.',
    noDevicesFound:
        'No se encontraron dispositivos BLE. Enciende el EEG y vuelve a escanear.',
    play: 'JUGAR',
    pickPlayer: 'Elige tu dispositivo EEG',
    pickTwo: 'Elige 2 jugadores',
    needTwoReal: 'Necesitas al menos 2 jugadores reales o usa el modo demo.',
    battle: 'Combate',
    player: 'Jugador',
    leave: 'Salir',
    rematch: 'Revancha',
    demo: 'demo',
    done: 'Listo',
    gameMode: 'Modo de juego',
    device: 'Dispositivo',
    analysis: 'Análisis',
    mindLevels: 'Niveles de Mente',
    signal: 'Señal',
    signalGood: '0 = buena',
    attention: 'Atención',
    meditation: 'Meditación',
    lowAlpha: 'Alfa baja',
    highAlpha: 'Alfa alta',
    lowBeta: 'Beta baja',
    highBeta: 'Beta alta',
    lowGamma: 'Gamma baja',
    highGamma: 'Gamma alta',
    attShort: 'Aten',
    medShort: 'Medi',
    lowAlphaShort: 'αBaja',
    highAlphaShort: 'αAlta',
    lowBetaShort: 'βBaja',
    highBetaShort: 'βAlta',
    lowGammaShort: 'γBaja',
    highGammaShort: 'γAlta',
    signalOffline: 'SIN SEÑAL',
    signalBadHint: 'Señal débil: colócate bien el casco',
    reconnecting: 'RECONECTANDO',
    reconnectingHint: 'Sin datos del casco. La partida sigue al reconectar.',
    demoChip: 'DEMO',
    powerSource: 'Fuente de señal',
    powerEsense: 'eSense (NeuroSky)',
    powerBands: 'Bandas crudas',
    recalibrate: 'Recalibrar',
    calibrating: 'Calibrando',
    calibratingHint: 'Mantente quieto y mira al frente',
    baselineReady: 'Línea base lista',
    powerFormula: 'ENG = β/(α+θ) · CAL = (α+θ)/β',
    powerConfidence: 'Confianza',
    epochsDiscarded: 'épocas descartadas',
    record: 'Grabar sesión',
    recording: 'Grabando',
    stopRecord: 'Detener',
    exportSession: 'Exportar sesión',
    exportHint: 'CSV + JSON en este dispositivo',
    exportDone: 'Sesión guardada',
    exportEmpty: 'Nada que exportar',
    exportPrivacy: 'Los datos se guardan solo en este dispositivo. No se suben a ningún servidor.',
    spectralCompare: 'Comparar espectro',
    spectralAsic: 'ASIC',
    spectralOwn: 'Propio',
    spectralBoth: 'Ambos',
    spectralWindow: 'Ventana',
    spectralPeak: 'Pico',
    spectralWaiting: 'Esperando RAW (512 Hz)…',
    spectralBias: 'sesgo',
    spectralFootnote: 'Reparto relativo por banda (%) sobre los últimos 4 s. r = Pearson entre ASIC y propio; sesgo y LoA de Bland–Altman en log10(propio/ASIC), 1.0 = factor 10.',
  );

  static const en = AppStrings._(
    playerMode: 'Player',
    researcherMode: 'Researcher',
    settings: 'Settings',
    bluetooth: 'Bluetooth',
    language: 'Language',
    comingSoon: 'Coming soon',
    attentionMeditation: 'Attention / Meditation',
    waveLevels: 'Wave levels',
    selectGame: 'Select a game',
    onePlayer: '1 Player',
    twoPlayers: '2 Players',
    demoMode: 'Demo mode',
    onePlayerSub: 'Vs. AI in demo mode',
    demoModeSub: 'Watch two demos play',
    scanBle: 'Scan BLE',
    scanning: 'Scanning…',
    bonded: 'Bonded',
    bondedLabel: 'Bonded',
    bondedFailed: 'Could not load bonded devices',
    addDemo: 'Add demo',
    connected: 'Connected',
    devices: 'Devices',
    discovered: 'Available devices',
    connect: 'Connect',
    connectFailed: 'Connection failed',
    noDevices: 'No devices connected',
    noDevicesHint: 'Connect an EEG via Bluetooth in Settings or use demo mode.',
    noDevicesFound: 'No BLE devices found. Turn on your EEG and scan again.',
    play: 'PLAY',
    pickPlayer: 'Pick your EEG device',
    pickTwo: 'Pick 2 players',
    needTwoReal: 'You need at least 2 real players or use demo mode.',
    battle: 'Battle',
    player: 'Player',
    leave: 'Leave',
    rematch: 'Rematch',
    demo: 'demo',
    done: 'Done',
    gameMode: 'Game mode',
    device: 'Device',
    analysis: 'Analysis',
    mindLevels: 'Mind Levels',
    signal: 'Signal',
    signalGood: '0 = good',
    attention: 'Attention',
    meditation: 'Meditation',
    lowAlpha: 'Low Alpha',
    highAlpha: 'High Alpha',
    lowBeta: 'Low Beta',
    highBeta: 'High Beta',
    lowGamma: 'Low Gamma',
    highGamma: 'High Gamma',
    attShort: 'Att',
    medShort: 'Med',
    lowAlphaShort: 'LAlpha',
    highAlphaShort: 'HAlpha',
    lowBetaShort: 'LBeta',
    highBetaShort: 'HBeta',
    lowGammaShort: 'LGamma',
    highGammaShort: 'HGamma',
    signalOffline: 'NO SIGNAL',
    signalBadHint: 'Weak signal: adjust the headset',
    reconnecting: 'RECONNECTING',
    reconnectingHint: 'No headset data. The match resumes on reconnect.',
    demoChip: 'DEMO',
    powerSource: 'Signal source',
    powerEsense: 'eSense (NeuroSky)',
    powerBands: 'Raw bands',
    recalibrate: 'Recalibrate',
    calibrating: 'Calibrating',
    calibratingHint: 'Sit still and look straight ahead',
    baselineReady: 'Baseline ready',
    powerFormula: 'ENG = β/(α+θ) · CAL = (α+θ)/β',
    powerConfidence: 'Confidence',
    epochsDiscarded: 'epochs discarded',
    record: 'Record session',
    recording: 'Recording',
    stopRecord: 'Stop',
    exportSession: 'Export session',
    exportHint: 'CSV + JSON on this device',
    exportDone: 'Session saved',
    exportEmpty: 'Nothing to export',
    exportPrivacy: 'Data stays on this device only. Nothing is uploaded to any server.',
    spectralCompare: 'Compare spectrum',
    spectralAsic: 'ASIC',
    spectralOwn: 'Own',
    spectralBoth: 'Both',
    spectralWindow: 'Window',
    spectralPeak: 'Peak',
    spectralWaiting: 'Waiting for RAW (512 Hz)…',
    spectralBias: 'bias',
    spectralFootnote: 'Relative band share (%) over the last 4 s. r = Pearson ASIC vs own; bias and LoA of Bland–Altman on log10(own/ASIC), 1.0 = a factor of 10.',
  );
}

/// Persistencia del idioma en `settings.json` dentro del directorio de soporte
/// de la aplicación (mismo patrón local-first que el tema y el progreso: sin
/// plugins ni servicios externos).
class LocaleSettingsStore {
  LocaleSettingsStore({Future<Directory> Function()? dirProvider, SettingsStore? store})
      : _store = store ?? SettingsStore(dirProvider: dirProvider);

  static const fileName = SettingsStore.defaultFileName;
  static const localeKey = 'locale';

  final SettingsStore _store;

  /// Devuelve el código guardado, o `null` si no hay fichero/clave legible.
  Future<String?> readLocale() async {
    final code = await _store.get(localeKey);
    return code is String && code.isNotEmpty ? code : null;
  }

  /// Guarda el código conservando el resto de claves de `settings.json`.
  Future<void> writeLocale(String code) => _store.set(localeKey, code);
}

/// Controla el idioma activo y expone los textos correspondientes.
class LocaleController extends ChangeNotifier {
  LocaleController({
    LocaleSettingsStore? store,
    String? systemLanguageCode,
  })  : _store = store ?? LocaleSettingsStore(),
        _systemLanguageCode = systemLanguageCode;

  /// Idiomas soportados por la app.
  static const supported = <String>['es', 'en'];

  /// Fallback cuando no hay nada guardado ni idioma de sistema reconocido.
  static const fallback = 'es';

  final LocaleSettingsStore _store;
  final String? _systemLanguageCode;

  Locale _locale = const Locale(fallback);
  bool _loaded = false;

  Locale get locale => _locale;

  /// `true` cuando el idioma ya se resolvió leyendo `settings.json`.
  ///
  /// La UI espera a este flag antes de pintar para no mostrar un frame en ES y
  /// cambiarlo a EN (parpadeo) en cada arranque.
  bool get loaded => _loaded;

  AppStrings get s =>
      _locale.languageCode == 'en' ? AppStrings.en : AppStrings.es;

  /// Normaliza `es-ES`, `EN_us`, … a un código soportado (fallback ES).
  static String normalize(String? code) {
    final base = (code ?? '').toLowerCase().split(RegExp('[-_]')).first;
    return supported.contains(base) ? base : fallback;
  }

  String get _systemLocaleCode {
    if (_systemLanguageCode != null) return _systemLanguageCode;
    try {
      return PlatformDispatcher.instance.locale.languageCode;
    } catch (_) {
      return fallback;
    }
  }

  /// Carga el idioma guardado; si no hay, el del sistema con fallback a ES.
  /// Marca [loaded] y notifica una sola vez.
  Future<void> load() async {
    final saved = await _store.readLocale();
    _locale = Locale(normalize(saved ?? _systemLocaleCode));
    _loaded = true;
    notifyListeners();
  }

  void setLocale(String code) {
    final next = normalize(code);
    if (_locale.languageCode == next) return;
    _locale = Locale(next);
    notifyListeners();
    unawaited(_store.writeLocale(next));
  }
}
