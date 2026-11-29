# LIFT AND COAST

Juego de estrategia de carreras para Amstrad CPC (Z80, Mode 0). No conduces: decides. Tu coche rojo sale
último y corre solo contra tres rivales; tú eliges circuito, neumáticos, aerodinámica, cuándo parar en boxes
y cuánto apretar, con un depósito que no llega para ir a fondo toda la carrera.

![Pantalla de estrategia](docs/img/strategy.png)

![Carrera en LA U](docs/img/race.png)

![Resultado](docs/img/result.png)

## Cómo se juega

1. **Pantalla de estrategia.** Arriba y abajo mueven el cursor; izquierda y derecha cambian circuito,
   neumático y aero. Verás la forma del circuito, cuánto desgasta su asfalto (`WEAR`) y qué llevan los rivales.
   Espacio o disparo lleva a la parrilla.
2. **Parrilla.** Cualquier tecla da la salida.
3. **Carrera.** Izquierda y derecha cambian el empuje (`SAVE`, `NORM`, `PUSH`): más punta y más consumo y
   desgaste, o al revés. Abajo pide o anula la parada; arriba elige qué neumáticos te pondrán.
   Parar es obligatorio: cada carrera usa dos compuestos.
4. **Resultado.** Puesto, tiempos, estrategia de cada coche y tu mejor vuelta. Una tecla vuelve a la estrategia.

Funciona con teclado (cursores y espacio) o joystick.

## Compilar

Probado en Ubuntu 24.04. El proyecto necesita el SDK [GlasnostFWK](https://github.com/johnlobo/GlasnostFWK)
y vive dentro de su carpeta `projects/`. Para los tests hace falta además
[BluePixel](https://github.com/johnlobo/BluePixel) al lado del SDK:

```
carpeta/
├── GlasnostFWK/
│   └── projects/liftandcoast/   este repositorio
└── BluePixel/                   solo para los tests
```

```sh
git clone https://github.com/johnlobo/GlasnostFWK.git
git clone https://github.com/johnlobo/liftandcoast.git GlasnostFWK/projects/liftandcoast
cd GlasnostFWK
bin/glasnost install-deps          # Boost, bison, flex... (una vez)
bin/glasnost install-toolchain     # compila CPCTelera Next en .toolchain/ (una vez, unos minutos, sin sudo)
bin/glasnost doctor                # todo en OK
cd projects/liftandcoast
../../bin/glasnost build           # escribe build/liftandcoast.dsk y build/liftandcoast.cdt
```

## Jugar

Sin compilar: descarga `liftandcoast.dsk` de la última [release](https://github.com/johnlobo/liftandcoast/releases/latest).

- **En el navegador:** abre [BluePixel Web](https://johnlobo.github.io/BluePixel/), carga
  `build/liftandcoast.dsk` en **File → Drive A:** y escribe `RUN"LIFTANDC`.
- **En tu emulador:** `../../bin/glasnost run` abre el DSK; la primera vez te ayuda a elegir emulador.
- **En un CPC real:** copia el `.dsk` a disquete o a tu lector de tarjetas. Aún no se ha probado en hardware real.

## Pruebas

Los tests juegan carreras en BluePixel headless y comprueban la pista, el tráfico, los boxes, el desgaste, el
combustible y cada pantalla, leyendo memoria y vídeo del CPC emulado.

```sh
cd ../../../BluePixel && LDFLAGS="-static" tools/build-headless.sh && cd -   # una vez
../../bin/glasnost build && scripts/run_tests.py                             # 152 tests, unos 2 a 3 minutos con 4 núcleos
scripts/run_tests.py Tyres Pit                                               # solo esas clases
```

Las ROMs del CPC salen de `BluePixel/web/roms`. Con otras rutas usa `BLUEPIXEL_HEADLESS` y `BLUEPIXEL_ROMS`.

## Cómo funciona

Cuatro coches autónomos corren en uno de cinco circuitos: giran en arco con 16 direcciones, levantan el pie antes
de cada curva y adelantan por otro de los tres carriles gracias al rebufo. El ritmo de cada coche varía en cada
vuelta. El juego empieza en la pantalla de estrategia (`menu.s`): arriba y abajo mueven el cursor, izquierda y derecha cambian
circuito, neumático y aero, y enseña lo que llevan los rivales; espacio o disparo lleva a la parrilla. En la parrilla siguen
valiendo los atajos: izquierda y derecha (cursores o joystick) eligen circuito; cualquier otra tecla empieza (el instante cambia el azar).
En carrera, izquierda y derecha cambian el empuje de tu coche (`SAVE`, `NORM`, `PUSH`; `push_table` en `tables.s`):
más punta y más consumo, o levantar antes y gastar menos. Antes de salir, arriba y abajo eligen neumático
(`S`, `M`, `H`): más agarre o más vida (`tyre_grip`, `tyre_rate`; `S` es con mucho el más rápido y el que antes
muere, `H` el que más dura y el más lento nuevo). Cuánto duran depende además del asfalto del circuito (abajo). Cada carrera usa dos compuestos: en boxes
nunca se pone el que se lleva (`tyre_order`), ni tú ni los rivales. El agarre se suma a la velocidad de curva y su mitad
a la punta. Se desgastan en las curvas, más con `PUSH`, y cada 256 unidades restan uno al agarre; con la barra vacía la
goma está muerta y cualquier compuesto cae a `GRIP_DEAD`, el peor agarre posible. Los rivales sortean el suyo y paran
en la vuelta sorteada, o antes si sus gomas han perdido `TYRE_WORN`. Con `A` (o el botón 2 del joystick) eliges la aerodinámica antes de salir: `S` más punta en
recta y menos agarre en curva, `C` al revés, `M` neutra (`aero_table`); los rivales también la sortean.
Box: en carrera, abajo lo pide o lo anula y arriba elige las gomas que te pondrán (una de las otras dos). Se entra desde el carril derecho de la
recta de meta (el coche va solo hacia él), hay un garaje por equipo y al salir se cede el paso. Parar es obligatorio: quien
no para (y corre por tanto con un solo compuesto) se clasifica detrás de los que sí. Se cierra cuando el líder empieza la última vuelta. Los estados están en
`pit_drive`.
La pantalla de estrategia dibuja la forma del circuito (`scripts/gen_circuits.py`) y el neumático elegido con su color,
`S` rojo, `M` amarillo, `H` blanco (`tyres.s`, escrito por `scripts/gen_tyres.py`).

Cada circuito tiene su asfalto (`SMOOTH`, `NORMAL` o `ROUGH`, en `CIRCUITS`), que elige la fila de `tyre_rate` y se ve
en la barra `WEAR` junto a las vueltas. Medido (coche del jugador, empuje `NORM`, parada en la vuelta 3 o 6): en liso y
normal la mejor pareja es `S` y luego `M`; en rugoso (SERPIENTE, ZIGZAG) `M` ya no aguanta y gana quien monta `H` de
segundo compuesto. Para medirlo otra vez: `scripts/levers.py 24 --only "S-M@3" "S-M@6" "S-H@3" "M-H@3"`.

En el juego la carrera se salta un fotograma de cada `SLOW_EVERY` (3): va un tercio más despacio con las mismas reglas.
Los tests y las medidas lo apagan (`slow_every`), y los tiempos del resultado cuentan fotogramas de juego.
El coche rojo, el del jugador, sale último. Las velocidades van en dieciseisavos de paso (`SPEED_STEP`), para que una
mejora pueda valer unos pocos puntos: la forma de cada vuelta es `FORM_STEP` y el rebufo, mucho más, `SLIP_GAIN` sobre
una punta de 64. Ningún coche pasa de `TOP_MAX`.
El rebufo lo da un coche delante en tu carril, a menos de `SLIP_DIST`, y dura `SLIP_TIME` (1 s) cuando deja de estarlo.
Mientras un coche lo tiene, el tuyo o un rival, deja una estela blanca detrás (`trail.s`): fija con coche delante, parpadeando en el
segundo que queda. Solo se ve en las rectas y sin cambiar de carril ni estar en boxes: en curva el rebufo sigue aunque no
se vea. Tampoco se dibuja sobre otro coche.

Los circuitos son datos: la lista `CIRCUITS` de `scripts/gen_circuits.py` (esquinas sobre una rejilla de 5 x 3,
velocidad de cada curva, combustible y vueltas) genera `circuits.s`. Para añadir uno, edita la lista y ejecuta el
script y `glasnost build`; el motor copia sus tablas a RAM al elegirlo (`circuit_load`).
Cada curva tiene su velocidad (en `CIRCUITS`) y cada coche su carácter: frena tarde o sale mejor
(los dos últimos campos de `CAR`).
El combustible no alcanza para la carrera a fondo: cada vuelta el coche calcula si le llega y levanta antes
(`fuel_plan`) o ataca; en el tuyo lo decide el empuje. Quema `burn_rate` por frame con gas, nada al coastear o frenar; la velocidad que regala el rebufo (`SLIP_GAIN`) no cuenta para el consumo, así que a rebufo se gasta menos.
La barra del HUD es el depósito; vacío, el coche va a `MIN_SPEED`.
La carrera dura las vueltas del circuito; el HUD muestra la vuelta, el orden y la vuelta de cada coche. Los coches
esperan en la línea de meta hasta que se pulsa una tecla; al acabar, cada uno se para pasada la
meta. Cuando han llegado todos sale el resultado: puesto, tiempo o diferencia (`NO PIT` quien no paró, detrás de
todos), neumáticos, vuelta de la parada, mejor vuelta (`!` la más rápida) y de tu coche aero, combustible sobrante y
tiempo en boxes. Se queda hasta que pulsas una tecla y vuelve a la pantalla de estrategia (`result.s`).

## Ficheros

Las esquinas redondeadas de la pista salen de `scripts/gen_corners.py` (`corner_*.png`) y las coloca
`gen_circuits.py`.

Los sprites del coche salen de `scripts/gen_car.py`, que escribe `assets/src/car.png`
(16 direcciones de 4x8 píxeles). Para cambiarlos: edita el script o el PNG y ejecuta
`glasnost build`, que regenera `assets/generated/`. El script sobrescribe el PNG.

Tu código se reparte por funcionalidad (constantes, macros y `.globl` en `common.inc`;
`circuits.s` es generado):

| Fichero | Contenido |
|---|---|
| `main.s` | arranque, bucle principal, un frame de carrera, carga del circuito |
| `data.s` | variables en RAM: coches, orden, estado de la carrera, circuito |
| `tables.s` | tablas constantes: parrilla, combustible, arcos, empuje, neumáticos, aero, velocidades |
| `keys.s` | menú previo (circuito, neumáticos, aero) y órdenes del jugador |
| `race.s` | parrilla, reinicio, vueltas, meta, orden de los coches |
| `strategy.s` | combustible, neumáticos y desgaste, aerodinámica |
| `hud.s` | panel y HUD |
| `result.s` | lo que se anota de cada coche y la pantalla de resultado |
| `menu.s` | pantalla de estrategia y sorteo de los rivales |
| `draw.s` | pista, coches y línea de meta |
| `trail.s` | la estela del rebufo |
| `car.s` | conducción: trayectoria, lift and coast, velocidad máxima, movimiento |
| `pit.s` | calle de boxes y máquina de estados de la parada |
| `traffic.s` | adelantamientos, cambios de carril, rebufo, ritmo de los de delante |

Un fichero nuevo se añade a `game_sources` de `glasnost.manifest.json`. Lo que otro fichero
necesite de él se declara con `::` en la etiqueta y `.globl` en `common.inc`. `jr` y `djnz` no
cruzan ficheros: usa `jp` o `call`. Lo que escribe `glasnost`
(`generated/`, y las claves `name`, `amsdos_name`, `profile`, `transparency` y
`extended_memory` de `glasnost.manifest.json`) se regenera con `glasnost config`: no lo
edites a mano.

## Medir las decisiones del jugador

`scripts/levers.py [carreras]` conduce las mismas carreras cambiando una sola decisión (gomas, aero, vuelta de parada,
empuje) y los perfiles `expert` y `poor`; `--grid` recorre las 18 combinaciones legales de gomas y parada, y
`--set tyre_grip+0=12` prueba una tabla sin compilar. `scripts/balance.py` compara a los coches entre sí.

`levers.py` no espera al barrido de pantalla (`no_wait` en RAM): la carrera es la misma, fotograma a fotograma, y sale
en unos dos tercios del tiempo. `--screen` mide como se juega; las órdenes que el script da en carrera llegan en otro
instante en cada modo, así que dos tablas solo se comparan si son del mismo. Para ir antes al grano: primero todas las
variantes con pocas carreras (`levers.py 4 --grid`) y luego muchas solo para las finalistas (`levers.py 24 --only ...`).
