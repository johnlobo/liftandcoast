# LiftAndCoast — Fase 1: un coche en un circuito de 4 curvas

## Objetivo

Prototipo mínimo jugable: un único coche que recorre un circuito cerrado con
4 curvas (una en cada esquina, tipo "rounded rectangle"/óvalo), con
conducción básica, cámara siguiendo al coche, scroll del tilemap y colisión
con los bordes de pista. Sin rivales, sin combustible, sin degradación de
neumáticos, sin HUD más allá de lo imprescindible.

## Decisiones heredadas (del diseño)

- Circuito: loop cerrado, 64×64 tiles de 8×8 px = 512×512 px.
- Cámara: fija al coche (scroll centrado en el jugador).
- Sprite del coche: 8 direcciones pre-renderizadas (N, NE, E, SE, S, SW, W, NW).
- Controles: teclado (cursores) + joystick.
- Tilemap del framework (fwk_tilemap_render_view) para el scroll.

## Alcance explícito de la Fase 1

Dentro:
- Movimiento del coche: acelerar, frenar/marcha atrás, girar (giro dependiente de la velocidad).
- Física arcade simple: velocidad, ángulo, aceleración, fricción, derrape ligero (opcional).
- Colisión con bordes de pista: el coche no sale del asfalto (rebote o frenado).
- Cámara + scroll del tilemap centrado en el coche.
- Sprite del coche elegido según su ángulo (8 direcciones).
- Entrada por teclado y joystick.

Fuera (fases posteriores):
- Rivales / IA.
- Combustible y "lift and coast".
- Degradación de neumáticos.
- Más tipos de curvas (chicanes, horquillas, etc.).
- HUD completo (posición, vueltas, tiempos).
- Vueltas/clasificación.

## Representación del circuito

- Mapa 64×64 tiles, cada tile 8×8 px.
- Tipos de tile (Fase 1, mínimo):
  - 0 = asfalto (conducible)
  - 1 = césped/borde (no conducible, colisión)
  - (futuro) 2 = piano, 3 = muro, etc.
- El circuito es un "rounded rectangle": rectas en los 4 lados + curvas de 90° en las 4 esquinas.
- Se autorá en Tiled (.tmx) y se convierte con el pipeline del framework (assets/assets.json),
  igual que examples/platformer. Salida: `game_map` (tilemap) + `game_tileset`.

## Estado del coche (struct)

Campos mínimos (8/16 bits según convenga, Z80-friendly):

- `car_x`, `car_y`: posición en el mundo (16 bits, en píxeles; o en unidades de 1/256 para sub-píxel).
- `car_angle`: ángulo discreto 0..7 (índice de las 8 direcciones) o ángulo fino (0..255) + índice derivado.
- `car_speed`: velocidad con signo (positiva = adelante, negativa = atrás), en unidades fijas.
- `car_steer`: entrada de giro actual (-1/0/+1) o acumulada.

Recomendación Fase 1: ángulo fino 0..255 (1.4° por paso) y derivar el índice de sprite con
`(angle + 16) >> 5` (8 sectores). Velocidad en unidades de 1/16 de px/frame para suavidad.

## Física arcade (Fase 1)

- Aceleración: `speed += accel` mientras se acelera, hasta `MAX_SPEED`.
- Freno: `speed -= brake` (más fuerte que la aceleración).
- Marcha atrás: si `speed <= 0` y se pulsa "abajo", `speed -= reverse_accel` hasta `-MAX_REVERSE`.
- Fricción: `speed -= sign(speed) * friction` cuando no se acelera ni frena.
- Giro: `angle += steer * (speed / TURN_FACTOR + MIN_TURN)` (gira más a mayor velocidad),
  solo si `|speed| > TURN_MIN_SPEED`.
- Derrape (opcional, puede ir a Fase 2): reducir la componente lateral de la velocidad.

Constantes iniciales a tunear en emulador:
- `CAR_ACCEL = 2` (unidades/frame)
- `CAR_BRAKE = 4`
- `CAR_FRICTION = 1`
- `CAR_MAX_SPEED = 64`
- `CAR_MAX_REVERSE = 16`
- `CAR_TURN = 3` (grados por frame a velocidad máxima)

## Colisión

Fase 1, mínimo viable:
- Muestrear 4 puntos del coche (esquinas del bounding box) o un único punto central + radio.
- Si el tile bajo un punto es "no asfalto", cancelar el movimiento de ese frame (o revertir posición).
- Alternativa más barata: un solo punto central + radio circular aproximado por tabla.
Recomendación Fase 1: punto central + radio, comprobando los 4 tiles alrededor (N/S/E/W) para
evitar atravesar esquinas. Suficiente para un prototipo.

## Cámara y scroll

- La cámara centra el coche en pantalla: `cam_x = car_x - 80`, `cam_y = car_y - 100` (clamped a los límites del mapa).
- Llamar a `fwk_tilemap_render_view` con la cámara cada frame.
- El coche se dibuja en posición fija de pantalla (centro) sobre el tilemap renderizado.

## Entrada

- Teclado: cursores (izq/der/arriba/abajo) vía `fwk_input_*` / bindings.
- Joystick: mapear igual que teclado (el framework soporta joystick; verificar en common.inc).

## Estructura de archivos (Fase 1)

- `common.inc`: constantes y macros del coche (CAR_*), tipos de tile, tamaño del mapa.
- `main.s`: init (fwk_project_init, video, input, tilemap), game loop (input → física → colisión → cámara → render).
- `car.s` (nuevo): física y colisión del coche (opcional separar; puede ir en main.s al principio).
- `assets/`: tileset + map del circuito oval (Tiled).

## Criterio de "Fase 1 terminada"

- El coche acelera, frena y gira de forma controlable.
- No puede salir del asfalto.
- El circuito (4 curvas) se ve completo al recorrerlo con scroll suave.
- El sprite del coche cambia de dirección al girar (8 direcciones).
- Funciona con teclado y joystick.
- Build limpio (`glasnost build`) y sin regresiones.

## Notas de implementación (Z80/CPC)

- Trabajar en unidades fijas (1/16 px) para evitar floats.
- Tablas de seno/coseno de 8 direcciones (o 32/256) para el movimiento: `dx = speed * cos(angle)`.
- El tilemap es 64×64 = 4096 bytes si es 1 byte/tile; cabe en RAM.
- Renderizar el coche después del tilemap (capa superior).
- Mantener el game loop determinista: input → update → render, un frame.

## Fases siguientes (recordatorio)

- Fase 2: más tipos de curvas + chicanes.
- Fase 3: 4 rivales con IA por waypoints.
- Fase 4: combustible + "lift and coast".
- Fase 5: degradación de neumáticos + HUD completo.
