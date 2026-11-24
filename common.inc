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
.globl game_corner_inner, game_corner_outer
.globl cars, wp_x, wp_y, wp_dir, vel_x, vel_y, track_rects, track_corners
.globl waiting, cpct_isAnyKeyPressed_asm
.globl burn_rate
.globl order, finished, race_laps, result_time, hud_drawn
.globl fwk_text_draw_small_digit
.globl corner_speed, turn_dist, fwk_system_frame_count

;; Solid Mode 0 bytes of the pens in assets/palette.json.
GRASS_BYTE   = 0x00              ;; pen 0, black
ASPHALT_BYTE = 0x0C              ;; pen 2, white

;; The track is a table of asphalt rectangles (track_rects in main.s). Straights
;; have three lanes: 44 lines wide (11 bytes), a car short of four.
.macro TRACK_RECT x, y, w, h     ;; bytes, lines; w <= 64 (cpct_drawSolidBox_asm)
    .db x, y, w, h
.endm
TRACK_END = 0                    ;; a first byte of 0 ends the table

;; Rounded corners, drawn over the rectangles (track_corners in main.s). x, y is the
;; corner of the track, at the side of the tile told by the quadrant.
CORNER_INNER_W = 5               ;; bytes
CORNER_INNER_H = 26
CORNER_OUTER_W = 5
CORNER_OUTER_H = 20
NW = 0
NE = 1
SW = 2
SE = 3
.macro CORNER x, y, quadrant, w, h, tiles
    .db x - ((quadrant & 1) * w), y - ((quadrant >> 1) * h), w, h
    .dw tiles + (quadrant * w * h)
.endm
.macro CORNER_INNER x, y, quadrant
    CORNER x, y, quadrant, CORNER_INNER_W, CORNER_INNER_H, game_corner_inner
.endm
.macro CORNER_OUTER x, y, quadrant
    CORNER x, y, quadrant, CORNER_OUTER_W, CORNER_OUTER_H, game_corner_outer
.endm

CAR_W = 3                        ;; bytes
CAR_H = 12                       ;; lines
;; Car record, one per car in the table cars. Position is 8.8: X and Y are the
;; integer parts. PREV_X, PREV_Y and DRAWN_DIR are what is on screen.
CAR_X_FRAC = 0
CAR_X = 1
CAR_Y_FRAC = 2
CAR_Y = 3
CAR_DIR = 4
CAR_SPEED = 5
CAR_MAX = 6                      ;; base top speed of this car
CAR_WP = 7                       ;; waypoint it drives to
CAR_DIST = 8                     ;; distance to it, in lines, saturated
CAR_PREV_X = 9
CAR_PREV_Y = 10
CAR_DRAWN_DIR = 11
CAR_SPRITES = 12                 ;; pointer to its 16 sprites
CAR_FOLLOW = 14                  ;; FOLLOW_DIST, or RELEASE_DIST while following
CAR_PACE = 15                    ;; cruising speed: its top one, or that of the car ahead
CAR_LANE = 16                    ;; LANE_RIGHT to LANE_LEFT
CAR_SHIFT = 17                   ;; 1 while changing lane (it occupies both)
CAR_FORM = 18                    ;; -1, 0 or 1 on top of CAR_MAX, drawn every lap
CAR_SLIP = 19                    ;; frames of slipstream left
CAR_TOP = 20                     ;; top speed now: CAR_MAX + CAR_FORM + slipstream
CAR_FROM = 21                    ;; CAR_DIST when the straight began, 0 = not set yet
CAR_TURN = 22                    ;; speed steps left of the arc of a corner
CAR_LIFT = 23                    ;; lines it coasts before braking at LIFT_DIST
CAR_EXIT = 24                    ;; it accelerates in frames whose count and this is 0: 0 = the best
CAR_LAP = 25                     ;; 0 until it first crosses the line
CAR_PLACE = 26                   ;; final place, 0 while it races
CAR_FUEL = 27                    ;; 16 bits
CAR_LAP_FUEL = 29                ;; CAR_FUEL when the lap began
CAR_SIZE = 31
CAR_COUNT = 4
CAR_SPRITE_SET = 576             ;; 16 sprites of CAR_W * CAR_H bytes

.macro CAR x, y, lane, max, team, lift, exit
    .db 0, x, 0, y, DIR_WEST, MIN_SPEED, max, LINE_WP, DIST_MAX, x, y, DIR_WEST
    .dw game_car_sprites + CAR_SPRITE_SET * team
    .db FOLLOW_DIST, max, lane, 0, 0, 0, max, 0, 0, lift, exit, 0, 0
    .dw FUEL_START, FUEL_START
.endm

WP_COUNT = 8
LANE_RIGHT = 0                   ;; offsets of a lane in wp_x and wp_y
LANE_STEP = WP_COUNT
LANE_LEFT = LANE_STEP * 2


;; On screen a byte is as wide as 4 lines are tall, so one step is worth the same
;; distance in every direction: x is y / 4 and diagonals by about 0.707 (within 2%).
;; 8.8 fixed point: VEL_Y = half a line.
VEL_Y      = 128
VEL_X      = 32
VEL_Y_DIAG = 91
VEL_X_DIAG = 23
VEL_Y_1    = 118                 ;; 22.5 degrees
VEL_X_1    = 12
VEL_Y_3    = 49                  ;; 67.5 degrees
VEL_X_3    = 30

;; Speeds are steps per frame (4 = 2 lines). Above 8 a car would move more than
;; 1 byte, which car_draw does not erase. Distances are in lines (1 byte = 4): the
;; car lifts inside LIFT_DIST + CAR_LIFT of its corner, enough to brake from 8 to 2 before
;; it turns, inside the turn_dist of its speed.
MIN_SPEED = 2
LIFT_DIST = 42
;; Nearer than FOLLOW_DIST a car takes the cruising pace of the one ahead, until
;; the gap opens to RELEASE_DIST (the band must exceed the 4 lines x is rounded to,
;; or the speed flickers). It slows with the car ahead only inside CLOSE_DIST, so
;; that a lift for a corner does not ripple back through the queue.
FOLLOW_DIST = 40
RELEASE_DIST = 56
CLOSE_DIST = 32
NEAR_DIST = 26                   ;; nearer than this it goes slower than the car ahead, as cars
                                 ;; of a lane 24 lines apart just clear each other in a corner
;; A corner is an arc: 3 headings, TURN_HOLD speed steps each, without accelerating.
;; It advances TURN_HOLD / 2 * (0.92 + 0.71 + 0.38) = 21 lines along both straights, its
;; radius (1 step is half a line; the sum is of the cosines of 22.5, 45 and 67.5). Each corner has its top speed (corner_speed in main.s).
;; The distance along x includes the fraction and aims at the centre of the byte, so
;; that rounding x down leaves the car in the byte of its lane.
X_CENTRE = 2                     ;; lines
X_FAR = 63                       ;; bytes; farther than this the distance saturates
CROSS_FAR = 2                    ;; off the lane by this or more (bytes, or pairs of lines)
                                 ;; it steers 45 degrees to it, else 22.5
TURN_HOLD = 21                   ;; turn_dist in main.s depends on it
TURN_STEPS = TURN_HOLD * 3
;; Overtaking: at least this long to the corner in both lanes, and no car within CLEAR_DIST
;; (|dx|*4+|dy|, of which some 15 are the width of the lane) in the other lane.
PASS_DIST = 56
LEAVE_DIST = 24                  ;; nor sooner than this after a corner: cars still come in
CLEAR_DIST = 64
RETURN_DIST = 72                ;; the same, to go back towards the right lane
;; Nearer than SLIP_DIST behind another car in its lane a car gains 1 speed step,
;; which lasts SLIP_TIME frames more.
SLIP_DIST = 128
SLIP_TIME = 240
RAND_SEED = 0x5A
RAND_TAPS = 0x1D                 ;; 8-bit Galois LFSR, period 255
RAND_STEPS = 3

;; The finish line crosses the bottom straight, driven to the west. Squares of 2 lines.
LINE_WP = WP_COUNT - 1           ;; waypoint at the end of that straight
LINE_X = 40
GRID_STEP = CAR_W * 2            ;; a car and as much room
GRID_X_1 = LINE_X + 1
GRID_X_2 = GRID_X_1 + GRID_STEP
GRID_X_3 = GRID_X_2 + GRID_STEP
GRID_X_4 = GRID_X_3 + GRID_STEP
LINE_Y = 154
LINE_H = 44
LINE_SQUARE = 2                  ;; bit of y that changes square
LINE_BYTE_0 = 0xAA               ;; pens 15 0 (white, black)
LINE_BYTE_1 = 0x55               ;; pens 0 15
WAIT_RELEASE = 2
WAIT_PRESS = 1

RACE_LAPS = 9                    ;; at most 9: the HUD shows one digit
STOP_X = 13                      ;; a finished car stops at STOP_X + STOP_STEP * place: each one
STOP_STEP = 5                    ;; behind the one before it, so that they never meet
PRACTICE = 255                   ;; as race_laps: no end, and no fuel burned
;; Fuel. On the throttle a car burns burn_rate of its speed every frame, and BURN_ACCEL more
;; when it accelerates; nothing while it coasts or brakes. FUEL_START does not last the
;; race flat out: the cars must lift before the corners (CAR_LIFT), see fuel_plan.
FUEL_START = 23800
FUEL_BAR = 16                    ;; FUEL_START / 256 / HUD_BAR_W, rounded up
BURN_ACCEL = 4
FUEL_SPARE = 3                   ;; * 256: more than this left over is to be spent
LIFT_STEP = 8
LIFT_MAX = 40                    ;; lines
COAST_FLOOR = 3
COAST_MASK = 7                   ;; off the throttle it loses a speed step every 8 frames
RESULT_FRAMES = 250              ;; from the last car home to the next race
RANK_MARGIN = 16                 ;; lines a car must lead by, for side by side cars not to flicker

;; HUD, on the grass inside the track: a title, and one cell per place with its
;; number, the colour of the car and its lap.
HUD_ITEMS = CAR_COUNT * 2 + 1    ;; the cells, the title and the fuel bars, one per frame
HUD_NONE = 0xFF
HUD_PRESS = 0x7E                 ;; title item before a race
HUD_FINISH = 0x7F                ;; title item when a car has finished
HUD_X = 20
HUD_CELL_Y = 139
HUD_CELL_W = 10                  ;; hud_ptr depends on it, and hud_places (5 characters)
HUD_SWATCH = 3                   ;; x inside the cell
HUD_SWATCH_W = 3
HUD_SWATCH_H = 9
HUD_LAP_Y = 141
HUD_DIGIT_W = 2
HUD_DIGIT_H = 5
HUD_BAR_Y = 150
HUD_BAR_W = 6
HUD_BAR_H = 3
FUEL_BYTE = 0x03                 ;; pen 8, green
FUEL_LOW_BYTE = 0x30             ;; pen 4, red: one byte left or less
FUEL_EMPTY_BYTE = 0x0C           ;; pen 2, grey
HUD_TITLE_X = 27
HUD_TITLE_Y = 126
HUD_TITLE_W = 26                 ;; 13 characters: every title has as many
HUD_CHAR_W = 2
HUD_TEXT_H = 9
TEAM_0 = 0x30                    ;; solid bytes of the pens of the bodies (scripts/gen_car.py)
TEAM_1 = 0x33
TEAM_2 = 0x0F
TEAM_3 = 0x3C

RANK_BIAS = 32                   ;; two lane steps of 16 lines, so as not to go below 0

PALETTE_SIZE = 16
DIST_MAX = 255                   ;; saturated distance in lines
DIR_HORIZONTAL = 4               ;; bit of E (4) and W (12), clear in N and S
DIR_MASK = 15                    ;; 16 headings, clockwise from N
DIR_LEFT_FROM = 9                ;; from 9 sixteenths clockwise, turning left is shorter
DIR_WEST = 12                    ;; N and W decrease a coordinate, E and S increase it
