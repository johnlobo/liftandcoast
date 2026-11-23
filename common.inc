;; Common definitions of this project, imported by every .s file: framework
;; headers, .globl declarations, constants and macros. The .s files hold only
;; code and data.
.include "cpctelera.h.s"
.include "ecs_profile.inc"
.include "core/ecs_manager.inc"
.include "core/ecs_behavior.inc"
.include "video/ecs_render.inc"

.include "assets/generated/assets.inc"

.globl fwk_project_init, fwk_system_wait_frame
.globl fwk_video_init, fwk_video_clear_visible, fwk_video_get_ptr
.globl fwk_input_init, fwk_input_set_bindings, fwk_input_update, fwk_input_held
.globl fwk_text_init, fwk_text_draw
.globl fwk_ecs_system_input
.globl fwk_tilemap_render_view
.globl fwk_zx7b_unpack
.globl cpct_setPalette_asm
.globl game_palette, game_ship_pixels, game_drone_pixels
.globl game_tileset, game_map, game_map_packed

;; Comprobacion defensiva de carry tras una llamada al framework.
;; Desactivada por defecto (cero ciclos). Para activarla en desarrollo:
;;   1. Pon GAME_DEBUG_CHECKS = 1
;;   2. Anade GAME_CHECK_OK justo despues de cada llamada a fwk_* que quieras comprobar.
GAME_DEBUG_CHECKS = 0
.macro GAME_CHECK_OK
.if GAME_DEBUG_CHECKS
    jp c, _game_fail
.endif
.endm

;; Actions the keyboard bindings produce. The first three are understood by the
;; framework input system (fwk_ecs_system_input); UP and DOWN are handled by
;; the steering system in main.s.
GAME_INPUT_LEFT  = 0x01
GAME_INPUT_RIGHT = 0x02
GAME_INPUT_UP    = 0x08
GAME_INPUT_DOWN  = 0x10

;; Entity types, free for your game to use.
GAME_T_PLAYER = 1
GAME_T_DRONE  = 2

;; One manager holds the player and the three drones.
GAME_CAP = 4

;; Where the player may go (screen bytes and lines). The text takes the top.
GAME_X_MAX = 76
GAME_Y_MIN = 44
GAME_Y_MAX = 192
GAME_SPEED_Y = 2

;; The background map is a strip along the bottom of the 200-line screen. Operators of the
;; assembler run left to right, hence the two steps.
GAME_MAP_PIXELS_Y = GAME_MAP_HEIGHT * 8
GAME_MAP_SCREEN_Y = 200 - GAME_MAP_PIXELS_Y

;; Text positions (byte column, scanline).
GAME_TEXT_X = 4
GAME_TEXT_Y_WELCOME = 4
GAME_TEXT_Y_TITLE = 16
GAME_TEXT_Y_HELP = 28

;; Drone patrol: the first leg is half a leg long, so a drone sweeps 20 bytes
;; either side of where it starts.
GAME_DRONE_FIRST_LEG = 20
GAME_DRONE_LEG = 40

;; Spawn row: components, type, x, y, width and height (bytes, lines), sprite,
;; behavior program.
.macro GAME_ROW comps, type, x, y, w, h, sprite, program
    .dw comps
    .db type, x, y, w, h
    .dw sprite
    .dw program
.endm

GAME_PLAYER_COMPS = ECS_C_RENDER|ECS_C_MOTION|ECS_C_INPUT
GAME_DRONE_COMPS  = ECS_C_RENDER|ECS_C_MOTION|ECS_C_BEHAVIOR

;; --- Lift and Coast -------------------------------------------------------

.globl cpct_drawSolidBox_asm, cpct_drawSprite_asm, game_car_sprites
.globl car_x, car_x_frac, car_y, car_y_frac, car_dir, car_speed, prev_x, prev_y, drawn_dir, wp_idx, wp_x, wp_y, track_rects, vel_x, vel_y

;; Solid Mode 0 bytes of the pens in assets/palette.json.
GRASS_BYTE   = 0x00              ;; pen 0, black
ASPHALT_BYTE = 0x0C              ;; pen 2, white

;; The track is a table of asphalt rectangles (track_rects in main.s). Straights
;; are two cars wide: 11 bytes the vertical ones, 36 lines the horizontal ones.
.macro TRACK_RECT x, y, w, h     ;; bytes, lines; w <= 64 (cpct_drawSolidBox_asm)
    .db x, y, w, h
.endm
TRACK_END = 0                    ;; a first byte of 0 ends the table

CAR_W = 4                        ;; bytes
CAR_H = 16                       ;; lines
CAR_START_X = 70
CAR_START_Y = 60
CAR_START_DIR = 4                ;; S; directions run clockwise, 0 = N
CAR_START_WP = 6                 ;; waypoint ahead of the start

WP_COUNT = 8

;; On screen a byte is as wide as 4 lines are tall, so one step is worth the same
;; distance in every direction: x is y / 4 and diagonals by about 0.707 (within 2%).
;; 8.8 fixed point: VEL_Y = half a line.
VEL_Y      = 128
VEL_X      = 32
VEL_Y_DIAG = 91
VEL_X_DIAG = 23

;; Speeds are steps per frame (MAX_SPEED 4 = 2 lines). Distances are in lines,
;; 4*|dx|+|dy|: the car lifts inside LIFT_DIST of a waypoint and reaches it inside
;; TURN_DIST. At MIN_SPEED it moves 1 line, so it cannot jump over a waypoint.
MAX_SPEED = 4
MIN_SPEED = 2
LIFT_DIST = 24
TURN_DIST = 5                    ;; reached when the distance is below this

PALETTE_SIZE = 16
DIST_MAX = 255                   ;; saturated distance in lines
DIR_MASK = 7
DIR_LEFT_FROM = 5                ;; from 5 eighths clockwise, turning left is shorter
DIR_EAST = 2                     ;; W = E + 4; N = 0, S = 4
