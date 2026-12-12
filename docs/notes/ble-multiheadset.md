# Dos cascos MindWave por BLE: qué se arregló y qué no depende de nosotros

Nota técnica para el issue #1 (dos MindWave Mobile 2 en un mismo teléfono,
modo bandas crudas, conservar sprites). Resume lo medido en el repo, no
especulación.

## 1. El bug que sí era nuestro: sólo se aplicaba la primera captura

Síntoma: con dos enlaces, uno se quedaba "seco" (el medidor no se movía) sin
desconectarse, y el otro iba bien. Con un solo casco no se notaba casi nunca.

Causa, en `NeuroSkyBle._onBytes`:

```dart
if (_dataFound) return;      // flag que se ponía a true y NUNCA se limpiaba
...
for (...) { _parser.feed(...); _dataFound = true; break; }   // break
```

Es decir: del primer `notify` se aplicaba **una** captura, y a partir de ahí el
flag impedía procesar cualquier otro byte. En BLE un notify trae a menudo
varias capturas (eSense + bandas + parpadeo) y, si llegan a ráfagas, más de un
frame completo. El resultado:

- El casco "activo" era simplemente el que ganó la carrera del primer paquete.
- El otro seguía conectado, con notificaciones llegando, y todos sus bytes se
  tiraban a la basura: exactamente el aspecto de un enlace hambreado.

`SppMindSource` (Bluetooth clásico) no tenía ni el flag ni el `break`, y por eso
el proyecto original en SPP con dos cascos no mostraba el problema. Eso apunta
a un bug introducido en el port, no a una limitación del hardware.

Arreglo (`lib/src/eeg/thinkgear_capture_sink.dart`): un único punto
`ThinkGearCaptureSink.feed(bytes)` que alimenta la máquina de estados y aplica
**todas** las capturas del buffer, devolviendo cuántas aplicó. BLE y SPP lo
comparten, así que ya no pueden divergir. Cubierto por tests: capturas
consecutivas en un mismo notify, frame partido entre dos notifies, checksum
corrupto y `poorSignal=200`.

## 2. Lo que también ayudaba al hambre: dos negociaciones en paralelo

`EegStore.connectBle` se podía invocar dos veces seguidas (dos toques en la
lista). Cada llamada abría su propia negociación de radio; la segunda acababa
en timeout porque los slots ya estaban tomados. Ahora está serializado con una
cola (`_connectQueue` + `Completer`), así que la segunda conexión espera.

Además, tras `discoverServices()` en Android se pide
`requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.high)`,
con try/catch porque no todos los fabricantes lo implementan. Es la única
palanca que el SO expone para el reparto de slots y para el intervalo de
conexión; no garantiza nada, pero es lo que hay.

## 3. Lo que NO controlamos (y conviene decir en el issue)

- **Un solo controlador BLE, dos enlaces**: el teléfono reparte sus slots de
  conexión entre periféricos. Con dos MindWave más un reloj o unos auriculares
  el presupuesto se agota y algunas conexiones se degradan o caen. No hay API
  de Flutter/Android para reservar ancho de banda por enlace.
- **Intervalo de conexión del firmware del MindWave**: el casco decide su
  `connection interval`; `ConnectionPriority` es una *petición*. Si el firmware
  no la acepta, seguimos a 1 Hz por enlace, que para eSense sobra pero para
  bandas crudas (~1 paquete `0x83`/s) deja poco margen.
- **`ASIC_EEG_POWER` llega a ~1 Hz**, igual que eSense. El modo bandas no da
  más resolución temporal que eSense: da **transparencia**, no más muestras.
- **Requisito práctico**: `minSdk 24` y Android 12+ con `BLUETOOTH_SCAN` y
  `BLUETOOTH_CONNECT`. En Android ≤11 hace falta `ACCESS_FINE_LOCATION`.

## 4. Bandas crudas en vez de eSense: sí, ya está

Hasta ahora la barra era una caja negra (el par que calcula el ASIC y punto).
Ahora hay **dos fuentes conmutables**, persistentes y visibles en Ajustes:

| Modo | Qué se muestra | De dónde sale |
|---|---|---|
| `esense` (por defecto) | `ATN` / `MDT` | `byteAttention` / `byteMeditation` del ASIC |
| `bands` | `ENG` / `CAL` | `β/(α+θ)` y `(α+θ)/β` desde el paquete `0x83` |

Detalles que importan si vas a comparar con tus números:

1. Las 8 bandas del `0x83` son **adimensionales**. Comparar valores absolutos
   entre sesiones o entre cascos no significa nada; sólo los ratios.
2. Se calcula sobre los `raw*` del modelo, **no** sobre los getters
   `delta…hgamma`: esos pasan por la normalización heredada del Java original
   (`1/raw · 1e6 · 100/1800`), que es **decreciente** y por tanto invierte los
   ratios. Para barras hay `EegData.bandPercent(raw)`, monótona y saturada.
3. Normalización por sesión, no global: `z = (log ratio − mediana) / MAD` con
   la línea base de las primeras 20 muestras válidas (≈20 s), y luego
   **congelada** —si se adaptara, el jugador entrenaría el umbral moviendo la
   cabeza—. Log porque los ratios se mueven multiplicativamente; mediana y MAD
   porque un parpadeo mete picos de 10× en delta y con media la línea base dura
   dos parpadeos. Suelo de `MAD` en 0.25 para que una señal plana no explote.
4. `score = 100/(1+e^(−1.4·z))`, así que **50 = tu línea base**. Dos jugadores
   en modos distintos no es comparable, por eso el modo es global por partida.
5. Mientras calibra, el par vale 50/50 y el HUD muestra `n/20` con botón
   *Recalibrar*. Nunca se inventa un puntaje.

Referencia del índice: Pope, A. T. et al., *Biocybernetic system evaluates
indices of operator engagement in automated task*, Biological Psychology 40
(1995) — el `β/(α+θ)` de NASA Langley.

## 5. Sobre los sprites y sonidos originales

Los 6 assets del proyecto original (`Elsa.png`, `Rumi.png`, `eva01.png`,
`sachiel.png`, `game_background.jpg`, `game_background2.jpg`) son personajes de
*Frozen*, *KPop Demon Hunters* y *Evangelion*: propiedad de Disney, Sony/Netflix
y Khara. Se retiraron del repo público, del APK y de la landing, y el arte del
juego se regeneró con generadores deterministas propios (`tool/gen_*.py`, sin
IA generativa).

Se pueden conservar **en tu fork local** para jugar en casa, pero no
distribuirlos: ni en un APK público ni en una release. Si quieres un tema
temático, la vía limpia es arte propio con la misma *sensación* (paleta, silueta,
fondo) sin los personajes.
