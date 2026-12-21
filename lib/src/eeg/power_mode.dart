/// De dónde sale la "potencia" que mueve el juego.
///
/// - [esense]: los índices propietarios de NeuroSky (`0x04`/`0x05`), tal cual. Es el
///   comportamiento histórico y el modo por defecto.
/// - [bands]: cómputo propio sobre las 8 bandas del ASIC (`0x83`), con ratios
///   auditables (ver `BandPowers`). Nada de caja negra.
enum EegPowerMode {
  esense,
  bands;

  /// Clave estable para `settings.json` (no usar `name` a pelo en disco).
  String get id => this == EegPowerMode.esense ? 'esense' : 'bands';

  static EegPowerMode fromId(Object? id) =>
      id == 'bands' ? EegPowerMode.bands : EegPowerMode.esense;
}
