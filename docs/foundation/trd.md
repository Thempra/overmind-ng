# Overmind NG — TRD (Technical Requirements Document)

Blueprint técnico. Decisiones canónicas; el resto de docs referencian aquí.

## 1. Stack

| Capa | Decisión | Versión fijada |
|---|---|---|
| Framework | **Flutter** (Android, iOS, Linux desktop) | SDK app `^3.5.4`; build local con `~/flutter_sdk` (Flutter 3.47 / Dart 3.13) |
| Motor de juego | **flame** (sprites, partículas, GameWidget/overlays) | 1.18.0 (pin exacto) |
| BLE | **flutter_blue_plus** | 1.32.0 (pin exacto) |
| Gráficas | **fl_chart** | ^0.66.2 |
| Estado | **provider** (ChangeNotifier + MultiProvider) | ^6.1.2 |
| Audio | **audioplayers** | ^6.0.0 |
| Permisos | **permission_handler** | 11.3.0 |
| Plataformas | **device_info_plus** ^10.1.0, **path_provider** ^2.1.5 |
| Idioma | i18n manual: `AppStrings` + `LocaleController` (sin gen l10n) | — |
| Lint/test | flutter_lints ^4.0.0, flutter_test, flame_test ^1.16.2, fake_async ^1.3.3 (pin ≥1.3.3) |

**Nota de build:** `~/flutter` (Dart 3.5.4) NO compila (`CardThemeData`); usar
`~/flutter_sdk`. `fake_async` 1.3.1 roto con SDK nuevo → `^1.3.3`.

## 2. Hardware y protocolo EEG

- Dispositivo objetivo: **NeuroSky MindWave Mobile 2** (chip ThinkGear ASIC).
- Protocolo: **ThinkGear Packet** `AA AA PLENGTH PAYLOAD CHECKSUM`, parseado por
  **máquina de estados** (`lib/src/eeg/thinkgear_parser.dart`) porque BLE
  entrega notificaciones fragmentadas. Nunca offsets fijos (error del original).
- Códigos de payload soportados (`lib/src/eeg/thinkgear_parser.dart`, formato
  TGAM real): `0x02` POOR_SIGNAL, `0x04` ATTENTION, `0x05` MEDITATION,
  `0x80` RAW_WAVE (16-bit con signo big-endian, 512 Hz), `0x83` ASIC_EEG_POWER
  (8 bandas de 3 bytes), `0xD5` EEG_BLINK_STRENGTH, `0xD7` EEG_BLINK_DETECTED.
  `0x04`/`0x05`/`0x02` van como `[código][valor]` sin byte de longitud.
- Normalización de bandas: la fórmula heredada del original
  (`proc = (1/raw)*1e6 * 100/1800`) es **decreciente** y sólo se conserva por
  compatibilidad con el port; no sirve para ratios ni para pintar barras. Para
  eso: `EegData.bandPercent()` (monótona) y el resolutor de §6.
- Señales y latencia reales (diseño de juego depende de esto, ver DISENO_JUEGOS):
  attention/meditation ~1 Hz con rampas 3-8 s; **blink** 0.4-1.3 s, discreto,
  refractario ~1 s → es la única señal "acción" fiable.

## 3. Transporte de datos

- **BLE (primary)**: escaneo por nombre, GATT notify; `NeuroSkyBle` expone
  `scan/bonded/ensurePermissions`. Tras descubrir servicios pide
  `ConnectionPriority.high` (sólo Android, con try/catch): es la única palanca
  del SO para el reparto de slots con dos cascos. Android 12+: `BLUETOOTH_SCAN`,
  `BLUETOOTH_CONNECT`; ≤SDK30: `ACCESS_FINE_LOCATION`. iOS:
  `NSBluetoothAlwaysUsageDescription`.
- **SPP/Classic (Android)**: MethodChannel/EventChannel nativo
  `overmind/spp` (`MainActivity.kt` + `SppClient` en Dart) para cascos
  emparejados por RFCOMM. Fusionado con LE en `EegStore.mergeBonded` (dedupe
  por MAC, orden alfabético).
- **Simulado**: `SimulatedMindSource` — timer 900 ms, random walk + blink
  estadístico; siempre disponible (demo/desktop).
- Abstracción: `MindSource` (connect/disconnect/stream/eeg) implementada por
  `NeuroSkyBle`, `SppMindSource`, `SimulatedMindSource`.
- **Un notify puede traer varias capturas**: BLE y SPP pasan los bytes por
  `ThinkGearCaptureSink`, que aplica **todas** las capturas del buffer y
  devuelve cuántas aplicó. Quedarse con la primera (el antiguo `_dataFound`)
  dejaba un enlace seco y es la causa del *starvation* con dos cascos.
- `EegStore.connectBle` está serializado con una cola: dos toques seguidos en
  la lista no deben abrir dos negociaciones de radio en paralelo.

## 4. Arquitectura de código

```
lib/
  main.dart                 # bootstrap: landscape, providers, tema
  src/
    theme.dart              # tokens OvermindColors + ThemeData (design-brief)
    i18n/l10n.dart          # AppStrings es/en + LocaleController
    eeg/                    # EegData (modelo vivo), ThinkGear parser,
                            # capturas (sink), bandas y resolutor de potencia
    ble/                    # MindSource + BLE + SPP + simulado
    state/                  # EegStore, ModeController, BattleThemeController,
                            # ProgressController, PowerModeController
                            # (persistencia JSON, ver SettingsStore)
    screens/                # home, settings, mode_selection, game, analizers,
      modes/                # player_mode_view, researcher_mode_view
    game/                   # battle_game (FLAME), battle_theme,
      games/                # balloon/falcon/seesaw logic
                            # mental_games (catálogo), mind_game_session (scaffold),
                            # signal_processor (EMA/histeresis/DDA/calibrador)
    widgets/                # ActionCard, etc.
```

Reglas:
- Los juegos **nunca** leen `EegData` crudo para premiar: todo pasa por
  `SignalProcessor` (knobs en §5).
- Todo minijuego mental usa el scaffold `MindGameSession`
  (calibrar→jugar→resultados) e implementa `GameLogic`
  (`build/update/meterValue/score/dispose`).
- Estado global solo vía provider; sin singletons nuevos salvo `SppClient.instance` (ya existente).

## 5. Primitivas de señal (signal_processor.dart)

- `SignalProcessor`: EMA attention/meditation; `blinkPulse(t)` (250 ms),
  `takeBlink(t)` (un disparo).
- `Calibrator`: 5 s de muestras → media/σ (σ clamp 4-20), `attPeak/medPeak`
  clamp 30-95 → umbrales de cada juego.
- `AdaptiveThreshold` (DDA por flow): arranca en baseline+1σ; cada 10 s,
  éxito <40% → −4, >75% → +4, límites 25-90.
- `Hysteresis.feed(v, on, off)`: entra en `on`, sale en `off` (p.ej. 55/45).

## 6. Fuentes de potencia (eSense vs bandas crudas)

El par `attention`/`meditation` 0-100 es el **único** contrato que ven los
juegos. De dónde sale ese par es configurable y persistente
(`settings.json` → `powerMode`: `esense` | `bands`).

```
EegData ──┬── eSense (0x04/0x05) ────────► attention/meditation tal cual
          ├── RAW (0x80, 512 Hz) ──► RawWaveBuffer (sin notify)
          └── bandas (0x83) ─► BandPowers ─► ratio ─► baseline ─► sigmoide
```

### 6.1. Por qué dos modos

- **eSense** (por defecto): viene ya calculado por el ASIC NeuroSky. Es
  opaco —no se sabe qué hizo— pero funciona con cualquier firme y es lo que
  el juego lleva usando desde el port.
- **Bandas crudas**: el paquete `0x83` trae las 8 bandas
  (`delta, theta, lowAlpha, highAlpha, lowBeta, highBeta, lowGamma,
  highGamma`) como enteros de 3 bytes, ~1 Hz. Son **adimensionales**: sólo
  los **ratios** son interpretables entre sesiones y entre cascos.

Ventaja del modo bandas: la barra deja de ser una caja negra. Es el punto que
pidió `neowalter` en el issue #1 y el que permite explicar en pantalla por qué
el medidor sube.

### 6.2. Índices

Índice de engagement de Pope (NASA Langley, 1995), el habitual en BCI:

```
ENG = β / (α + θ)        β = lowBeta + highBeta
CAL = (α + θ) / β        α = lowAlpha + highAlpha
                         θ = theta
```

Se calcula sobre los `raw*` de `EegData`, **nunca** sobre los getters
`delta…hgamma`: esos pasan por una normalización heredada del Java original
(`_proc = (1/raw)·1e6·100/1800`) que es **decreciente** —a más potencia, menos
barra— y por tanto invierte los ratios. Para pintar barra hay
`EegData.bandPercent(raw)`, monótona y saturada suave
(`100·raw/(raw+1000)`, 50 en la potencia de referencia).

### 6.3. Normalización por sesión (mediana + MAD)

Los ratios absolutos varían entre personas y entre colocaciones del casco, así
que se normalizan contra una línea base **de la propia sesión**
(`BandBaseline`, 20 muestras válidas ≈ 20 s, luego se **congela**):

```
z      = (log(ratio) − mediana(log ratio)) / spread
spread = max(1.4826 · MAD, 0.25)
score  = 100 / (1 + e^(−1.4·z))          → 50 = línea base
```

- **Log**, porque los ratios se mueven multiplicativamente (doblar ≠ sumar).
- **Mediana y MAD**, no media y σ: un parpadeo mete picos de 10× en delta y
  con media la línea base queda inservible en dos parpadeos.
- **Suelo de spread 0.25**: sin él, un MAD de 0 (simulación, señal plana)
  haría explotar el z.
- **Congelada**: si siguiera adaptándose, el jugador entrenaría el umbral
  moviendo la cabeza en vez de concentrándose.
- Mientras calibra, el par vale 50/50 y el HUD muestra `n/20` con el botón
  *Recalibrar*; el puntaje nunca se inventa.

### 6.4. Dónde vive

- `lib/src/eeg/band_power.dart` — `BandPowers`, `BandBaseline`.
- `lib/src/eeg/power_mode.dart` — enum + `id` estable para JSON.
- `lib/src/eeg/power_source.dart` — `EegPower`, `EegPowerResolver`, `PowerProbe`.
- `lib/src/state/power_mode_controller.dart` — modo + baseline persistidos.
- El modo es **global por partida** y **visible** en Ajustes: dos jugadores no
  pueden estar en modos distintos (el duelo compara las mismas unidades).
- Todo es Dart puro en `lib/src/eeg/`: vale igual en Android, iOS, Linux,
  macOS y Windows sin tocar canales de plataforma.

### 6.5. Simulación

`SimulatedMindSource` mantiene dos estados latentes (`_engagement`,
`_relax`) de los que deriva **a la vez** eSense y bandas, emitiendo `raw`
coherente con su propia vista. Si las bandas se generasen por su cuenta, el
modo bandas en escritorio (la única plataforma sin casco) sería ruido puro y
no habría forma de verificar la feature.

## 7. Persistencia

Sin BD. Ficheros JSON en `getApplicationSupportDirectory()`
(ver backend-schema §3 para esquemas y claves). Todo pasa por `SettingsStore`
(read-merge-write sobre un JSON por fichero), así que añadir una preferencia no
reescribe las demás ni pisa claves de otras versiones.

## 8. Testing y QA

- `flutter test`: parser ThinkGear (frames fragmentados/checksum), SPP client
  (MethodChannel mock), fuentes simuladas, signal_processor, game logic
  (fake_async), store/controladores, render smoke.
- `flutter analyze` limpio; SonarQube: proyecto en `sast.thempra.net`
  (`sonar-project.properties`).
- Coverage local en `coverage/`.

## 9. Build / release / deploy

- APK: `export PATH=$HOME/flutter_sdk/bin:$PATH && flutter pub get && flutter build apk --release`
  → `build/app/outputs/flutter-apk/app-release.apk` (~50 MB).
- Entrega por Telegram: **enlace directo**, nunca adjunto MEDIA. catbox.moe
  refuse → subir a **gofile** (`api.gofile.io/servers` → upload) y reportar
  commit, tamaño, sha256.
- Push: solo Forgejo (`origin` main); remoto GitHub da 403 con las creds actuales.
- CI: Forgejo Actions para `flutter analyze` + `flutter test` (si se añade,
  usar imagen Flutter 3.47).

## 10. Pitfalls conocidos

- `CardThemeData` exige SDK nuevo → no tocar `~/flutter` viejo.
- APK viejo en `build/` persiste: comprobar timestamp antes de entregar.
- Warnings Gradle/KGP: no-fatales.
- BLE en desktop Linux: ofrecer solo si hay pila; demo siempre disponible.
- En la batalla el viewport usa píxeles lógicos reales; escalar todo con
  `k = altura/1080` para no distorsionar en tablets/desktop.
- No premiar cruces instantáneos de umbral (ruido 1 Hz): siempre EMA +
  histéresis + sostenimiento (ver §5).
