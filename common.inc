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
;; the steering system in car.s.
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
.globl game_corner_inner, game_corner_outer, game_ramp
.globl cars, wp_x, wp_y, wp_dir, vel_x, vel_y
.globl circuits, circuits_count, wp_count, line_x, lane_length, fuel_start, circuit_number
.globl cpct_isKeyPressed_asm
.globl pit_x, pit_end, pit_places
.globl fwk_text_draw_small_u8
.globl aero_choice, aero_table
.globl tyre_choice, tyre_grip, tyre_rate, rand, asphalt
.globl push_mode, push_table
.globl waiting, cpct_isAnyKeyPressed_asm
.globl burn_rate
.globl order, finished, race_laps, result_time, hud_drawn
.globl fwk_text_draw_small_digit
.globl corner_speed, turn_dist, fwk_system_frame_count

;; Solid Mode 0 bytes of the pens in assets/palette.json.
GRASS_BYTE   = 0x00              ;; pen 0, black
ASPHALT_BYTE = 0x0C              ;; pen 2, white

;; A circuit is a list of asphalt boxes (PANEL_BOX) and one of corners, see circuits.s. The
;; straights have three lanes: 32 lines wide (8 bytes), room for three cars and not four.
TRACK_END = 0                    ;; a first byte of 0 ends the list of corners

;; Rounded corners, drawn over the rectangles (tables of circuits.s). x, y is the
;; corner of the track, at the side of the tile told by the quadrant.
CORNER_INNER_W = 4               ;; bytes
CORNER_INNER_H = 14
CORNER_OUTER_W = 3
CORNER_OUTER_H = 12
RAMP_W = 4                       ;; end of the pit lane, 45 degrees
RAMP_H = 16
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

CAR_W = 2                        ;; bytes
CAR_H = 8                        ;; lines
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
CAR_FORM = 18                    ;; -FORM_STEP, 0 or FORM_STEP on top of CAR_MAX, drawn every lap
CAR_SLIP = 19                    ;; frames of slipstream left
CAR_TOP = 20                     ;; top speed now: CAR_MAX + form, push, drag, half the grip and slipstream
CAR_FROM = 21                    ;; CAR_DIST when the straight began, 0 = not set yet
CAR_TURN = 22                    ;; speed steps left of the arc of a corner
CAR_LIFT = 23                    ;; lines it coasts before braking at LIFT_DIST
CAR_EXIT = 24                    ;; it accelerates in frames whose count and this is 0: 0 = the best
CAR_LAP = 25                     ;; 0 until it first crosses the line
CAR_PLACE = 26                   ;; final place, 0 while it races
CAR_FUEL = 27                    ;; 16 bits
CAR_LAP_FUEL = 29                ;; CAR_FUEL when the lap began
CAR_ALONG = 31                   ;; how far it is along its straight, see car_along
CAR_STEPS = 32                   ;; whole steps it moves in this frame
CAR_RES = 33                     ;; and what is left for the next
CAR_PUSH = 34                    ;; added to its top speed, signed: the push of the player
CAR_BURN = 35                    ;; added to the fuel it burns in a frame, signed
CAR_AUTO = 36                    ;; 0 for the player, who decides how early to lift
CAR_TYRE = 37                    ;; TYRE_S, TYRE_M or TYRE_H
CAR_WEAR = 38                    ;; 16 bits, up to TYRE_LIFE * 256
CAR_GRIP = 40                    ;; added to the speed of the corners, and half to the top speed, signed
CAR_HARD = 41                    ;; added to the wear in a frame, signed: the push of the player
CAR_BOX = 42                     ;; 1 when it asks for the pit
CAR_PIT = 43                     ;; state in the pit, 0 on the track
CAR_NEXT = 44                    ;; tyres of its next stop
CAR_STOPS = 45
CAR_TIMER = 46                   ;; frames left of the stop
CAR_PIT_LAP = 47                 ;; a rival stops from this lap on
CAR_AERO = 48                    ;; AERO_S, AERO_M or AERO_C
CAR_DRAG = 49                    ;; added to its top speed, signed
CAR_DOWN = 50                    ;; added to its speed in the corners, signed
CAR_SIZE = 51
CAR_COUNT = 4
CAR_SPRITE_SET = 256             ;; 16 sprites of CAR_W * CAR_H bytes

.macro CAR x, y, lane, max, team, lift, exit
    .db 0, x, 0, y, DIR_WEST, MIN_SPEED, max, 0, DIST_MAX, x, y, DIR_WEST
    .dw game_car_sprites + CAR_SPRITE_SET * team
    .db FOLLOW_DIST, max, lane, 0, 0, 0, max, 0, 0, lift, exit, 0, 0
    .dw 0, 0
    .db DIST_MAX, 0, 0, 0, 0, team, TYRE_M, 0, 0, 0, 0
    .db 0, 0, 0, 0, 0, 0, AERO_M, 0, 0
.endm

WP_MAX = 16                      ;; waypoints a circuit can have
CIRCUIT_SIZE = 19 + WP_MAX * 9
LANE_RIGHT = 0                   ;; offsets of a lane in wp_x and wp_y
LANE_STEP = WP_MAX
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

;; Speeds are sixteenths of a step per frame (4 steps = 2 lines). Above 8 a car would move more than
;; 1 byte, which car_draw does not erase. Distances are in lines (1 byte = 4): the
;; car lifts inside LIFT_DIST + CAR_LIFT of its corner, enough to brake from 8 to 2 before
;; it turns, inside the turn_dist of its speed.
SPEED_STEP = 16                  ;; speeds are in sixteenths of a step per frame
MIN_SPEED = 32
TOP_MAX = 128                    ;; 8 steps: no car goes faster, see above
LIFT_DIST = 34
;; Nearer than FOLLOW_DIST a car takes the cruising pace of the one ahead, until
;; the gap opens to RELEASE_DIST (the band must exceed the 4 lines x is rounded to,
;; or the speed flickers). It slows with the car ahead only inside CLOSE_DIST, so
;; that a lift for a corner does not ripple back through the queue.
FOLLOW_DIST = 28
RELEASE_DIST = 40
CLOSE_DIST = 24
NEAR_DIST = 19                   ;; nearer than this it goes slower than the car ahead, as cars
                                 ;; of a lane 24 lines apart just clear each other in a corner
;; A corner is an arc: 3 headings, TURN_HOLD speed steps each, without accelerating.
;; It advances TURN_HOLD / 2 * (0.92 + 0.71 + 0.38) = 21 lines along both straights, its
;; radius (1 step is half a line; the sum is of the cosines of 22.5, 45 and 67.5). Each corner has its top speed (corner_speed in data.s).
;; The distance along x includes the fraction and aims at the centre of the byte, so
;; that rounding x down leaves the car in the byte of its lane.
X_CENTRE = 2                     ;; lines
X_FAR = 63                       ;; bytes; farther than this the distance saturates
CROSS_FAR = 2                    ;; off the lane by this or more (bytes, or pairs of lines)
                                 ;; it steers 45 degrees to it, else 22.5
TURN_LAST = 8                    ;; in the last steps of the arc, it ends on the lane
TURN_HOLD = 15                   ;; turn_dist in tables.s depends on it
TURN_STEPS = TURN_HOLD * 3
;; Overtaking: at least this long to the corner in both lanes, and no car within CLEAR_DIST
;; (|dx|*4+|dy|, of which some 15 are the width of the lane) in the other lane.
PASS_DIST = 44
LEAVE_DIST = 18                  ;; nor sooner than this after a corner: cars still come in
CLEAR_DIST = 44
RETURN_DIST = 50                ;; the same, to go back towards the right lane
;; Nearer than SLIP_DIST behind another car in its lane a car gains SLIP_GAIN,
;; which lasts SLIP_TIME frames more once that car is no longer there: CAR_SLIP is
;; SLIP_TIME while it is.
SLIP_DIST = 90
SLIP_GAIN = 24
PASS_GAIN = 3                    ;; a car changes lane for more than this
FORM_STEP = 8
SLIP_TIME = 50
;; The trail behind a car while it has slipstream, a car length of streaks: steady with
;; a car ahead, blinking in the SLIP_TIME that is left once it is gone.
TRAIL_SIZE = 3                   ;; record of each car in trails: on, x, y
TRAIL_CLEAR = 40                 ;; lines past the start of a straight before it shows
TRAIL_BLINK = 8                  ;; bit of the frame count
TRAIL_LEFT_BYTE = 0xAE           ;; white (pen 15) left pixel, asphalt right one
TRAIL_RIGHT_BYTE = 0x5D          ;; and the other way round
SLOW_EVERY = 3                   ;; the race moves in 2 of every 3 frames: a third slower, same rules
RAND_SEED = 0x5A
RAND_TAPS = 0x1D                 ;; 8-bit Galois LFSR, period 255
RAND_STEPS = 3

;; The finish line crosses the bottom straight, driven to the west. Squares of 2 lines.
GRID_STEP = CAR_W * 2            ;; a car and as much room
GRID_2 = 1 + GRID_STEP           ;; from the line
GRID_3 = GRID_2 + GRID_STEP
GRID_4 = GRID_3 + GRID_STEP
LINE_Y = 124
LINE_H = 32
PIT_LINE_Y = 108
PIT_LINE_H = 12
LINE_SQUARE = 2                  ;; bit of y that changes square
LINE_BYTE_0 = 0xAA               ;; pens 15 0 (white, black)
LINE_BYTE_1 = 0x55               ;; pens 0 15
ORDER_BOX = 2                    ;; of push_key
ORDER_NEXT = 3
LAPS_MAX = 15                    ;; the HUD keys pack the lap in 6 bits
;; The pit, on the inside of the straight of the line. A car goes in and out by the ends of
;; its wall, drives at PIT_SPEED along the lane and stops in its garage, above it.
PIT_IN = 1                       ;; states
PIT_LANE = 2
PIT_UP = 3
PIT_STOP = 4
PIT_DOWN = 5
PIT_OUT = 6
PIT_MERGE = 7
PIT_SPEED = 32
PIT_TIME = 60                    ;; frames of a stop
PIT_FIRST = 4                    ;; first lap a rival may stop on
PIT_LANE_Y = 110
PIT_GARAGE_Y = 99
PIT_AWAY_Y = 102                 ;; above it a car is in its garage, clear of the lane
PIT_OFF_Y = 118                  ;; above it a car that goes in is off the right lane
PIT_NEAR = 3                     ;; bytes between cars in the lane
PIT_GAP = 10                     ;; a car that near the entry stops another from going in
RIGHT_LANE_Y = 126
MERGE_AHEAD = 8                  ;; bytes free ahead and behind to come out
MERGE_BEHIND = 22
DIR_N = 0
DIR_S = 8
DIR_SW = 10
DIR_NW = 14
WAIT_RELEASE = 2
KEY_RIGHT = 0x0200               ;; Key_CursorRight, Key_CursorLeft, Joy0_Right and Joy0_Left of
KEY_LEFT = 0x0101                ;; CPCtelera
JOY_RIGHT = 0x0809
JOY_LEFT = 0x0409
KEY_UP = 0x0100                  ;; and the same of up and down
KEY_DOWN = 0x0400
JOY_UP = 0x0109
KEY_A = 0x2008                   ;; and Key_A and Joy0_Fire2: the aerodynamics
JOY_FIRE2 = 0x2009
JOY_DOWN = 0x0209
WAIT_PRESS = 1

STOP_X = 22                      ;; a finished car stops at line_x - STOP_X + STOP_STEP * place: each
STOP_STEP = 4                    ;; one behind the one before it, so that they never meet
PRACTICE = 255                   ;; as race_laps: no end, and no fuel burned
;; Fuel. On the throttle a car burns burn_rate of its speed every frame, and BURN_ACCEL more
;; when it accelerates; nothing while it coasts or brakes. The fuel of a circuit does not last the
;; race flat out: the cars must lift before the corners (CAR_LIFT), see fuel_plan.
BURN_ACCEL = 4
FUEL_SPARE = 3                   ;; * 256: more than this left over is to be spent
LIFT_STEP = 8
LIFT_MAX = 40                    ;; lines
COAST_FLOOR = 48
COAST_STEP = 2                   ;; speed lost in a frame off the throttle
RESULT_FRAMES = 150              ;; from the last car home to the result
WAIT_RESULT = 3                  ;; as waiting: the result is on screen, for a key
WAIT_RESULT_RELEASE = 4          ;; and until the keys are released
RES_BEGAN = 0                    ;; record of a car for the result: race_clock when its lap began,
RES_BEST = 2                     ;; its fastest lap (0xFFFF none), race_clock at the flag,
RES_TIME = 4                     ;; frames in the pit, tyres at the start and lap it went in
RES_PITTIME = 6
RES_TYRE = 8
RES_STOPLAP = 9
RES_SIZE = 10                    ;; result_ptr depends on it
RES_CIRCUIT_Y = 22               ;; layout of the result, in lines and bytes
RES_HEAD_Y = 44
RES_RULE_Y = 56
RES_ROWS_Y = 64
RES_ROW_H = 16                   ;; result_row depends on it
RES_BAND_H = 15
RES_END_Y = 126
RES_GRID_Y = 148
RES_FUEL_Y = 160
RES_PIT_Y = 172
RES_SWATCH_X = 8
RES_NAME_X = 12
RES_GAP_X = 26
RES_TYRE_X = 44
RES_PIT_X = 56
RES_BEST_X = 66
RES_FINISH_X = 34
RES_GAINED_X = 58
RES_AERO_X = 12
RES_BAR_X = 40
RES_PITTIME_X = 20
TEXT_BYTE = 0xFF                 ;; solid byte of the pen of the font
LEFT_PIXEL = 0xAA                ;; and of only one of its two pixels
WAIT_STRATEGY = 5                ;; as waiting: the strategy screen, for a key
WAIT_STRATEGY_RELEASE = 6        ;; and until the keys are released
KEY_SPACE = 0x8005               ;; Key_Space and Joy0_Fire1 of CPCtelera
JOY_FIRE1 = 0x1009
PICK_AERO = 3                    ;; picks of a rival: tyres, lap of the stop, next tyres, aero
PICK_SIZE = 4                    ;; rival_ptr depends on it
MENU_ROWS = 3                    ;; circuit, tyres, aero
MENU_ROW_Y = 22                  ;; layout of the strategy screen, in lines and bytes
MENU_ROW_H = 26                  ;; menu_draw_row depends on it
MENU_BAND_H = 24
MENU_LINE2 = 11
MENU_BAR_H = 7
MENU_NAME_X = 4
MENU_VALUE_X = 22
MENU_LAPS_X = 22                 ;; on the second line of the row
MENU_WEAR_X = 38                 ;; and the wear of its asphalt
MENU_WEAR_BAR_X = 48
MENU_MAP_X = 60                  ;; as MAP_X, MAP_Y of scripts/gen_circuits.py
MENU_MAP_Y = 21
MENU_ICON_X = 14                 ;; the tyre of the row of the tyres, a line above it
MENU_ICON_W = 6                  ;; bytes and lines of the sprites of scripts/gen_tyres.py
MENU_ICON_H = 22
MENU_BAR1_X = 36
MENU_LABEL2_X = 50
MENU_BAR2_X = 64
MENU_RULE_Y = 111
MENU_HEAD_Y = 115
MENU_RIVAL_Y = 126               ;; one every 10 lines, menu_rivals depends on it
MENU_RTYRE_X = 36
MENU_RAERO_X = 54
SPEED_SCALE = 7                  ;; and SCALE + what aero_table adds
CORNER_SCALE = 7
RIGHT_PIXEL = 0x55
RANK_MARGIN = 12                 ;; lines a car must lead by, for side by side cars not to flicker

;; HUD, on the grass inside the track: a title, and one cell per place with its
;; number, the colour of the car and its lap.
HUD_TYRE = HUD_PUSH + PUSH_MODES ;; letter of the tyres, and their wear
HUD_BOX = HUD_TYRE + 2
HUD_NEXT = HUD_TYRE + 3
HUD_AERO = HUD_TYRE + 4
HUD_ITEMS = HUD_TYRE + 5         ;; the cells, the title and the fuel, push, tyres and pit of the player
HUD_PUSH = CAR_COUNT + 2         ;; first item of the push modes
HUD_PUSH_X = 42
HUD_PUSH_Y = 160
HUD_PUSH_W = 10
HUD_PUSH_H = 11
AERO_S = 0                      ;; more top speed, less grip in the corners
AERO_M = 1
AERO_C = 2                       ;; the other way round
AEROS = 3
TYRE_S = 0
TYRE_M = 1
TYRE_H = 2
TYRES = 3
TYRE_WORN = 12                   ;; a rival with this much lost does not wait for its lap
TYRE_LIFE = 16                   ;; sixteenths of grip a tyre can lose; bytes of its bar
GRIP_DEAD = -14                  ;; grip of a worn out tyre, signed
HUD_TYRE_X = 11
HUD_TYRE_Y = 187
HUD_BOX_X = 48
HUD_BOX_Y = 173
HUD_BOX_W = 7
HUD_NEXT_X = 65
HUD_NEXT_Y = 174
HUD_AERO_X = 78
HUD_AERO_Y = 174
HUD_WEAR_X = 15
HUD_WEAR_Y = 189
PUSH_SAVE = 0
PUSH_NORM = 1
PUSH_PUSH = 2
PUSH_MODES = 3
HUD_NONE = 0xFF
HUD_BLINK = 0x40                 ;; bit of the frame count
HUD_NAME = 0x70                  ;; + number of the circuit
HUD_PRESS = 0x7E                 ;; title item before a race
HUD_FINISH = 0x7F                ;; title item when a car has finished
HUD_X = 41
HUD_CELL_Y = 187
HUD_CELL_W = 10                  ;; hud_ptr depends on it, and hud_places (5 characters)
HUD_SWATCH = 2                   ;; x inside the cell
HUD_SWATCH_W = 2
HUD_SWATCH_H = 9
HUD_LAP_Y = 189
HUD_DIGIT_W = 2                  ;; two of them
HUD_DIGIT_H = 5
HUD_BAR_X = 11
HUD_BAR_Y = 176
HUD_BAR_W = 24
HUD_BAR_H = 5
FUEL_BYTE = 0x03                 ;; pen 8, green
FUEL_LOW_BYTE = 0x30             ;; pen 4, red: one byte left or less
FUEL_EMPTY_BYTE = 0x0C           ;; pen 2, grey
HUD_TITLE_X = 6
HUD_TITLE_Y = 161
HUD_TITLE_W = 26                 ;; 13 characters: every title has as many
HUD_CHAR_W = 2
HUD_TEXT_H = 9
TEAM_0 = 0x30                    ;; solid bytes of the pens of the bodies (scripts/gen_car.py)
TEAM_1 = 0x33
TEAM_2 = 0x0F
TEAM_3 = 0x3C


PANEL_LINE = 0x3F                ;; solid byte of a dark pen
TYRE_BYTE = 0xF0                 ;; pen 5, orange
PANEL_END = 0xFF
.macro PANEL_BOX x, y, w, h, byte
    .db x, y, w, h, byte
.endm
.macro PANEL_TEXT x, y, text
    .db x, y
    .asciz text
.endm

PALETTE_SIZE = 16
DIST_MAX = 255                   ;; saturated distance in lines
DIR_HORIZONTAL = 4               ;; bit of E (4) and W (12), clear in N and S
DIR_MASK = 15                    ;; 16 headings, clockwise from N
DIR_LEFT_FROM = 9                ;; from 9 sixteenths clockwise, turning left is shorter
DIR_WEST = 12                    ;; N and W decrease a coordinate, E and S increase it

;; Symbols shared between the game files, by the file that defines them.
.globl along, along_s, circuit, circuit_boxes, circuit_corners, circuit_laps   ;; data.s
.globl circuit_name, clear, coasting, cross, cross_s, follows
.globl fuel_bar, gap_min, hud_cell, hud_char, hud_item, hud_lap_digits
.globl hud_lap_text, hud_laps, hud_next, hud_next_x, limit, main_dir
.globl pace, push_held, rank_pos, try_lane
.globl box_bytes, box_texts, diag_dir, grid, hud_finish, hud_places   ;; tables.s
.globl hud_press, push_names, team_bytes, tyre_letters
.globl circuit_load   ;; main.s
.globl push_key, push_set, start_key   ;; keys.s
.globl car_flag, car_ix, car_line, line_straight, race_end, race_reset   ;; race.s
.globl rank_update
.globl aero_set, burn, corner_limit, fuel_plan, tyre_set, tyre_wear   ;; strategy.s
.globl boxes_draw, circuit_clear, hud_init, hud_update, panel_draw, two_digits   ;; hud.s
.globl car_draw, cars_each, line_draw, track_draw, wipe   ;; draw.s
.globl axis_distance, car_drive, car_move, rand_next, table_get   ;; car.s
.globl in_pit, pit_drive, pit_enter, pit_plan   ;; pit.s
.globl car_along, overtake, traffic   ;; traffic.s
.globl trail_erase, trail_draw   ;; trail.s
.globl trails, trail_ptr, trail_x, trail_y
.globl slow_every, slow_left, no_wait, circuit_maps, tyre_icons
.globl tyre_order, tyre_bars
.globl race_clock, results, res_by_place, result_start, result_tick, result_lap   ;; result.s
.globl result_flag, result_key, result_show
.globl screen_start   ;; main.s
.globl fuel_level   ;; hud.s
.globl final_place, hud_none
.globl rival_picks, rival_ptr, menu_row, strategy_show, strategy_key   ;; menu.s
.globl circuit_copy, key_either, rand_next
.globl res_ground, res_names, res_box, res_pick, res_print, res_rule, result_texts   ;; result.s
