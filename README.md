# LIFT AND COAST

Proyecto creado con `glasnost new` (plantilla `ecs-welcome`, framework 2.0.0-beta.2-100-gd1c8996).
Cuatro coches autónomos dan vueltas a un circuito: 8 waypoints (uno por curva), giran en arco con 16 direcciones,
levantan el pie antes de cada curva y adelantan por otro de los tres carriles gracias al rebufo.
El ritmo de cada coche varía en cada vuelta.
Cada curva tiene su velocidad (`corner_speed` en `main.s`) y cada coche su carácter: frena tarde o sale mejor
(los dos últimos campos de `CAR`).
El combustible no alcanza para la carrera a fondo: cada vuelta el coche calcula si le llega y levanta antes
(`fuel_plan`) o ataca. Quema `burn_rate` por frame con gas, nada al coastear o frenar; el rebufo no gasta más.
La barra del HUD es el depósito; vacío, el coche va a `MIN_SPEED`.
La carrera dura `RACE_LAPS` vueltas; el HUD muestra la vuelta, el orden y la vuelta de cada coche. Los coches
esperan en la línea de meta hasta que se pulsa una tecla; al acabar, cada uno se para pasada la
meta y, cuando han llegado todos, vuelven a ella.

```sh
glasnost build      # compila a build/ (LIFTANDC.BIN, .CDT y .DSK)
glasnost run        # abre el .DSK en el emulador: RUN"LIFTANDC
glasnost test       # comprueba el proyecto y que compila
glasnost config --title "OTRO TITULO"   # cambia título, vídeo o memoria extendida
```

`python3 -m unittest discover -s tests -v` (tras compilar) juega en BluePixel headless y
comprueba vueltas completas, coche siempre en asfalto, 50 pasos por segundo y pantalla limpia.

Las esquinas redondeadas de la pista salen de `scripts/gen_corners.py` (`corner_*.png`) y se colocan
en la tabla `track_corners` de `main.s`.

Los sprites del coche salen de `scripts/gen_car.py`, que escribe `assets/src/car.png`
(16 direcciones de 6x12 píxeles). Para cambiarlos: edita el script o el PNG y ejecuta
`glasnost build`, que regenera `assets/generated/`. El script sobrescribe el PNG.

Tu código está en `main.s` y `common.inc`. Lo que escribe `glasnost`
(`generated/`, y las claves `name`, `amsdos_name`, `profile`, `transparency` y
`extended_memory` de `glasnost.manifest.json`) se regenera con `glasnost config`: no lo
edites a mano. Para usar un sistema del framework añade su componente
en `ecs.components` y su módulo en `modules` de `glasnost.manifest.json`, y ejecuta
`glasnost config` para regenerar lo generado. Guía paso a paso (mapa y sprites importados de PNG y TMX,
animación, colisiones): `docs/guide/first-game.md` en el SDK.

## Repositorio

Este proyecto es un repositorio Git independiente del framework y no tiene remoto.
Crea el suyo en tu hosting y enlázalo con `glasnost remote <URL>` (rechaza la URL del
framework); después, `git push -u origin main`. `glasnost update` solo usa ramas locales:
no hace fetch ni push.
