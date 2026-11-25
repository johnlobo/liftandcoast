.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _DATA

cars:: .ds CAR_COUNT * CAR_SIZE  ;; copied from grid at the start of a race
order:: .ds CAR_COUNT            ;; numbers of the cars from first to last
finished:: .db 0                 ;; cars that have seen the chequered flag
waiting:: .db 0                  ;; WAIT_RELEASE or WAIT_PRESS before a race, 0 in it
race_laps:: .db 0
result_time:: .db 0              ;; frames left of the result, once all have finished
rank_pos: .db 0                  ;; place compared with the next one in this frame
hud_item: .db 0                  ;; item of the HUD checked in this frame
hud_lap_text: .ascii "  LAP "
hud_lap_digits: .ascii " 1"
    .ascii "/"
hud_laps: .ascii " 9"
    .asciz "  "
hud_next: .dw hud_none           ;; next character of the title
hud_next_x: .db 0
hud_char: .db 0                  ;; string of one character
hud_none: .db 0
push_mode:: .db 0                ;; order of the player: PUSH_SAVE, PUSH_NORM, PUSH_PUSH
tyre_choice:: .db TYRE_M          ;; of the player
aero_choice:: .db AERO_M         ;; and its aerodynamics
push_held: .db 0                 ;; 1 while its key is still down
hud_cell: .db 0                  ;; cell of the item being drawn
hud_drawn:: .ds HUD_ITEMS        ;; what each one shows, HUD_NONE when nothing

;; The circuit being raced, copied from its tables in circuits.s (generated). One waypoint
;; per corner for each lane: the line of a car driving on the right of the straights, in
;; the middle and on the left. The lines never cross, so cars can go side by side
;; through corners. wp_dir is the direction of the straight that ends at the waypoint.
circuit:
circuit_boxes:   .dw 0           ;; asphalt, pit lane
circuit_corners: .dw 0
circuit_name:    .dw 0
fuel_start::     .dw 0
circuit_laps:    .db 0
fuel_bar:        .db 0           ;; fuel / 256 of each byte of the bar
wp_count::       .db 0
line_x::         .db 0
pit_x::          .db 0           ;; ends of the pit lane
pit_end::        .db 0
pit_places::     .ds CAR_COUNT   ;; x of the cars in their garages
wp_x::           .ds WP_MAX * 3
wp_y::           .ds WP_MAX * 3
wp_dir::         .ds WP_MAX
lane_length::    .ds WP_MAX      ;; lines a straight is longer by in each lane to the left
corner_speed::   .ds WP_MAX
circuit_number:: .db 0

main_dir: .db 0                  ;; direction of the straight being driven
along:    .db 0                  ;; |target - position| along it, and 1 in
along_s:  .db 0                  ;; along_s when the target is the smaller one
cross:    .db 0                  ;; the same across it
cross_s:  .db 0
try_lane: .db 0                  ;; lane being considered for overtaking
follows:  .db 0                  ;; 1 when some car ahead sets the pace
gap_min:  .db 0                  ;; gap below which the car follows
coasting: .db 0                  ;; 1 while the car of this turn is off the throttle
limit:    .db 0                  ;; top speed for this frame: corner, car very close
clear:    .db 0                  ;; gap another lane needs to be clear
rand::    .db RAND_SEED
pace:     .db 0                  ;; cruising speed for this frame

.area _CODE

;; Starting grid of each car: the player, 0, is the last one (x is counted from the line and the rest set by race_reset): two staggered columns, with the length of a car between each
;; one and the next. The first has its nose on the line, on the inside of the first corner.
;; Cars of a column are 48 lines apart, more than FOLLOW_DIST.
grid:
    CAR GRID_4, 146, LANE_LEFT, 64, 0, 8, 0
    CAR 1, 126, LANE_RIGHT, 64, 1, 0, 1
    CAR GRID_2, 146, LANE_LEFT, 64, 2, 8, 0
    CAR GRID_3, 126, LANE_RIGHT, 64, 3, 0, 1

;; Fuel burned in a frame at each half step of speed, half the square of the speed: going
;; slower saves
burn_rate:: .db 0, 0, 1, 1, 2, 3, 5, 6, 8, 10, 13, 15, 18, 21, 25, 28, 32

;; Distance below which the arc begins, by speed: what the arc advances along the
;; straight, plus the mean delay, half the movement of a frame
turn_dist:: .db 16, 16, 16, 16, 17, 17, 18, 19, 18

box_texts: .asciz "NO "
    .asciz "YES"
    .asciz "OK "
box_bytes: .db FUEL_EMPTY_BYTE, FUEL_LOW_BYTE, FUEL_BYTE
push_names: .asciz "SAVE"
    .asciz "NORM"
    .asciz "PUSH"
;; Top speed, fuel burned in a frame on the throttle and lines it lifts and wear of the
;; tyres in a frame, by push mode
push_table:: .db -4, -1, 32, -1
    .db 0, 0, 12, 0
    .db 12, 2, 0, 1
;; Grip of new tyres (added to the speed of the corners) and wear in a frame: S, M, H
tyre_grip:: .db 6, 4, 2
tyre_rate:: .db 4, 3, 2
tyre_letters: .ascii "SMH"          ;; and then those of the aerodynamics: straights, middle, corners
    .ascii "SMC"
;; Top speed and grip in the corners added by each aerodynamics, in sixteenths
aero_table:: .db 6, -4
    .db 0, 0
    .db -6, 4
hud_places: .asciz "1    2    3    4"
hud_finish: .asciz "   FINISH    "
hud_press:  .asciz "PRESS ANY KEY"
team_bytes: .db TEAM_0, TEAM_1, TEAM_2, TEAM_3

;; 8.8 displacement of one speed step, per heading
vel_x::
    .dw 0, VEL_X_1, VEL_X_DIAG, VEL_X_3, VEL_X, VEL_X_3, VEL_X_DIAG, VEL_X_1
    .dw 0, -VEL_X_1, -VEL_X_DIAG, -VEL_X_3, -VEL_X, -VEL_X_3, -VEL_X_DIAG, -VEL_X_1
vel_y::
    .dw -VEL_Y, -VEL_Y_1, -VEL_Y_DIAG, -VEL_Y_3, 0, VEL_Y_3, VEL_Y_DIAG, VEL_Y_1
    .dw VEL_Y, VEL_Y_1, VEL_Y_DIAG, VEL_Y_3, 0, -VEL_Y_3, -VEL_Y_DIAG, -VEL_Y_1

;; Diagonal that corrects the position across a straight, by its direction and
;; whether the target is the smaller coordinate: direction / 2 + sign.
diag_dir: .db 2, 14, 6, 2, 6, 10, 10, 14

_main::
    call fwk_project_init
    call fwk_video_init
    ld hl, #game_palette
    ld de, #PALETTE_SIZE
    call cpct_setPalette_asm
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible

    call panel_draw
    call hud_init
    call circuit_load

loop:
    call fwk_system_wait_frame
    ld hl, #car_draw             ;; first, ahead of the beam
    call cars_each
    ld a, (waiting)
    or a
    jr z, race_frame
    call hud_update
    call start_key
    jr loop
race_frame:
    call push_key
    ld hl, #car_drive
    call cars_each
    ld hl, #car_move
    call cars_each
    ld hl, #car_line
    call cars_each
    call rank_update
    call hud_update
    call race_end
    jr loop



;; Copy the tables of circuit_number, draw it and put the cars on its grid.
;; Modified: AF,BC,DE,HL,IX,IY
circuit_load:
    ld a, (circuit_number)
    add a, a
    ld e, a
    ld d, #0
    ld hl, #circuits
    add hl, de
    ld a, (hl)
    inc hl
    ld h, (hl)
    ld l, a
    ld de, #circuit
    ld bc, #CIRCUIT_SIZE
    ldir
    ld a, (circuit_laps)
    ld (race_laps), a
    ld hl, #hud_laps
    call two_digits
    ld hl, #circuit_clear        ;; grass, then the track
    call boxes_draw
    call track_draw
    ld h, #LINE_Y
    ld b, #LINE_H
    call line_draw
    ld h, #PIT_LINE_Y
    ld b, #PIT_LINE_H
    call line_draw
    jp race_reset

;; The race starts with a key pressed after all were released: the one of RUN, or one
;; held from before, does not count. Left and right choose the circuit
;; instead, up and down the tyres of the player and A its aerodynamics.
;; Modified: AF,BC,DE,HL,IX,IY
start_key:
    call cpct_isAnyKeyPressed_asm    ;; NZ when there is one
    or a
    ld hl, #waiting
    jp z, _sk_released
    ld a, (hl)
    cp #WAIT_PRESS
    ret nz
    ld de, #KEY_RIGHT
    ld hl, #JOY_RIGHT
    call key_either
    jr nz, _sk_next
    ld de, #KEY_LEFT
    ld hl, #JOY_LEFT
    call key_either
    jr nz, _sk_previous
    ld de, #KEY_UP
    ld hl, #JOY_UP
    call key_either
    ld c, #TYRES - 1             ;; one back
    jr nz, _sk_tyre
    ld de, #KEY_DOWN
    ld hl, #JOY_DOWN
    call key_either
    ld c, #1
    jr nz, _sk_tyre
    ld de, #KEY_A
    ld hl, #JOY_FIRE2
    call key_either
    jr nz, _sk_aero
    xor a
    ld (waiting), a
    ld a, (fwk_system_frame_count)       ;; when the key is pressed changes the race
    ld hl, #rand
    xor (hl)
    jr nz, _sk_seed
    ld a, #RAND_SEED
_sk_seed:
    ld (hl), a
    ret
_sk_aero:
    ld a, (aero_choice)
    inc a
    cp #AEROS
    jr c, _sk_aero_set
    xor a
_sk_aero_set:
    ld (aero_choice), a
    ld ix, #cars
    call aero_set
    ld a, #WAIT_RELEASE
    ld (waiting), a
    ret
_sk_tyre:
    ld a, (tyre_choice)
    add a, c
    cp #TYRES
    jr c, _sk_chosen
    sub #TYRES
_sk_chosen:
    ld (tyre_choice), a
    ld ix, #cars
    call tyre_set
    ld a, #WAIT_RELEASE
    ld (waiting), a
    ret
_sk_next:
    ld a, (circuits_count)
    ld b, a
    ld a, (circuit_number)
    inc a
    cp b
    jr c, _sk_load
    xor a
    jr _sk_load
_sk_previous:
    ld a, (circuit_number)
    or a
    jr nz, _sk_before
    ld a, (circuits_count)
_sk_before:
    dec a
_sk_load:
    ld (circuit_number), a
    jp circuit_load
_sk_released:
    ld (hl), #WAIT_PRESS
    ret

;; Orders of the player in the race, once per press: left and right change the push, down
;; asks for the pit or not, up chooses the tyres it will get. Modified: AF,BC,DE,HL
push_key:
    ld de, #KEY_RIGHT
    ld hl, #JOY_RIGHT
    call key_either
    ld c, #1
    jr nz, _pk_pressed
    ld de, #KEY_LEFT
    ld hl, #JOY_LEFT
    call key_either
    ld c, #-1
    jr nz, _pk_pressed
    ld de, #KEY_DOWN
    ld hl, #JOY_DOWN
    call key_either
    ld c, #ORDER_BOX
    jr nz, _pk_pressed
    ld de, #KEY_UP
    ld hl, #JOY_UP
    call key_either
    ld c, #ORDER_NEXT
    jr nz, _pk_pressed
    xor a
    ld (push_held), a
    ret
_pk_pressed:
    ld hl, #push_held
    ld a, (hl)
    or a
    ret nz
    inc (hl)
    ld a, c
    cp #ORDER_BOX
    jr z, _pk_box
    cp #ORDER_NEXT
    jr z, _pk_next
    ld a, (push_mode)
    add a, c
    cp #PUSH_MODES               ;; -1 is out too
    ret nc
    jr push_set
_pk_box:
    ld hl, #(cars + CAR_BOX)
    ld a, (hl)
    xor #1
    ld (hl), a
    ret
_pk_next:
    ld hl, #(cars + CAR_NEXT)
    ld a, (hl)
    inc a
    cp #TYRES
    jr c, _pk_store
    xor a
_pk_store:
    ld (hl), a
    ret

;; Set the push of the player, in A. Modified: AF,DE,HL
push_set:
    ld (push_mode), a
    ld e, a
    add a, a
    add a, a
    ld e, a
    ld d, #0
    ld hl, #push_table
    add hl, de
    ld a, (hl)
    ld (cars + CAR_PUSH), a
    inc hl
    ld a, (hl)
    ld (cars + CAR_BURN), a
    inc hl
    ld a, (hl)
    ld (cars + CAR_LIFT), a
    inc hl
    ld a, (hl)
    ld (cars + CAR_HARD), a
    ret

;; In: DE, HL = keys. Out: NZ when one of them is pressed. Modified: AF,BC,DE,HL
key_either:
    push de
    call cpct_isKeyPressed_asm
    pop hl
    ret nz
    jp cpct_isKeyPressed_asm

;; Count the car of IX when it crosses the line: its position before this frame, the
;; one drawn, was on the other side. Modified: AF,HL
car_line:
    call line_straight
    ret nz
    ld a, (line_x)
    cp CAR_X(ix)
    ret c                        ;; not there yet
    cp CAR_PREV_X(ix)
    ret nc                       ;; already past it
    jp lap_start

;; Put the cars back on the grid and wait for a key. Modified: AF,BC,DE,HL
race_reset:
    ld hl, #grid
    ld de, #cars
    ld bc, #(CAR_COUNT * CAR_SIZE)
    ldir
    ld ix, #cars
    ld b, #CAR_COUNT
    ld de, #CAR_SIZE
_rr_car:
    ld a, (line_x)
    add a, CAR_X(ix)
    ld CAR_X(ix), a
    ld CAR_PREV_X(ix), a
    ld a, (wp_count)
    dec a
    ld CAR_WP(ix), a
    ld hl, (fuel_start)
    ld CAR_FUEL(ix), l
    ld CAR_FUEL+1(ix), h
    ld CAR_LAP_FUEL(ix), l
    ld CAR_LAP_FUEL+1(ix), h
    push de
    ld a, CAR_AUTO(ix)           ;; the rivals draw their tyres
    or a
    ld a, (tyre_choice)
    jr z, _rr_tyre
    call rand_next
    and #3
    cp #TYRES
    jr c, _rr_tyre
    ld a, #TYRE_M
_rr_tyre:
    call tyre_set
    ld CAR_NEXT(ix), #TYRE_H
    ld a, CAR_AUTO(ix)
    or a
    jr z, _rr_planned
    call rand_next               ;; lap of its stop: later on harder tyres
    and #3
    add a, CAR_TYRE(ix)
    add a, #PIT_FIRST
    ld CAR_PIT_LAP(ix), a
    call rand_next
    and #3
    cp #TYRES
    jr c, _rr_next
    ld a, #TYRE_M
_rr_next:
    ld CAR_NEXT(ix), a
_rr_planned:
    ld a, CAR_AUTO(ix)           ;; aerodynamics: that of the player, or drawn
    or a
    ld a, (aero_choice)
    jr z, _rr_aero
    call rand_next
    and #3
    cp #AEROS
    jr c, _rr_aero
    ld a, #AERO_M
_rr_aero:
    call aero_set
    pop de
    add ix, de
    djnz _rr_car
    xor a
    ld (finished), a
    ld (result_time), a
    ld (push_held), a
    ld a, #PUSH_NORM
    call push_set
    ld a, #WAIT_RELEASE
    ld (waiting), a
    xor a
    ld hl, #order                ;; the player is the last of the grid
    ld b, #CAR_COUNT
_rr_order:
    inc a
    and #(CAR_COUNT - 1)
    ld (hl), a
    inc hl
    djnz _rr_order
    ret

;; Start another race RESULT_FRAMES after the last car finishes.
;; Modified: AF,BC,DE,HL,IX
race_end:
    ld a, (finished)
    cp #CAR_COUNT
    ret nz
    ld hl, #result_time
    ld a, (hl)
    or a
    jr nz, _re_count
    ld (hl), #RESULT_FRAMES
    ret
_re_count:
    dec (hl)
    ret nz
    ld hl, #car_wipe
    call cars_each
    jp race_reset

;; Wipe the drawing of the car of IX. Modified: AF,BC,DE,HL
car_wipe:
    ld l, CAR_PREV_X(ix)
    ld h, CAR_PREV_Y(ix)
    ld bc, #(CAR_H * 256 + CAR_W)
    jp wipe

;; The car of IX crosses the line: a lap more, or the end of its race when the laps
;; are done or another car has finished. Modified: AF,HL
lap_start:
    ld a, CAR_PLACE(ix)
    or a
    ret nz
    ld a, (race_laps)
    cp CAR_LAP(ix)
    jr z, _ls_flag
    ld a, (finished)
    or a
    jr nz, _ls_flag
    inc CAR_LAP(ix)
    ld a, CAR_LAP(ix)
    dec a
    ret z                        ;; the first lap begins: nothing used yet
    call pit_plan
    jp fuel_plan
_ls_flag:
    ld hl, #finished
    inc (hl)
    ld a, (hl)
    ld CAR_PLACE(ix), a
    ret

;; Once a lap: lift earlier if the fuel does not last the race at the pace of the last
;; lap, and later if there is some to spare. Modified: AF,BC,DE,HL
fuel_plan:
    ld a, CAR_AUTO(ix)
    or a
    ret z                        ;; the player decides
    ld l, CAR_LAP_FUEL(ix)
    ld h, CAR_LAP_FUEL+1(ix)
    ld e, CAR_FUEL(ix)
    ld d, CAR_FUEL+1(ix)
    ld CAR_LAP_FUEL(ix), e
    ld CAR_LAP_FUEL+1(ix), d
    or a
    sbc hl, de                   ;; HL = used in the lap
    ex de, hl                    ;; DE = it, HL = left
    ld a, (race_laps)
    sub CAR_LAP(ix)
    inc a
    ld b, a                      ;; laps to go, 1 or more
_fp_lap:
    or a
    sbc hl, de
    jr c, _fp_save
    djnz _fp_lap
    ld a, h
    cp #FUEL_SPARE
    ret c                        ;; just enough
    ld a, CAR_LIFT(ix)
    sub #LIFT_STEP
    jr nc, _fp_store
    xor a
    jr _fp_store
_fp_save:
    ld a, CAR_LIFT(ix)
    add a, #LIFT_STEP
    cp #LIFT_MAX
    jr c, _fp_store
    ld a, #LIFT_MAX
_fp_store:
    ld CAR_LIFT(ix), a
    ret

;; Burn the fuel of a frame at the speed of the car of IX, plus B units, down to 0. Nothing
;; in practice nor after the flag. Modified: AF,DE,HL
burn:
    ld a, (race_laps)
    cp #PRACTICE
    ret z
    ld a, CAR_PLACE(ix)
    or a
    ret nz
    ld a, CAR_SLIP(ix)
    or a
    ld a, CAR_SPEED(ix)
    jr z, _bu_rate
    sub #SLIP_GAIN               ;; the slipstream gives its extra speed for free
    jr nc, _bu_rate
    xor a
_bu_rate:
    rrca
    rrca
    rrca
    and #0x1F                    ;; half steps
    ld hl, #burn_rate
    call table_get
    add a, b
    add a, CAR_BURN(ix)
    jp p, _bu_amount             ;; saving when it burns nothing
    xor a
_bu_amount:
    ld e, a
    ld d, #0
    ld l, CAR_FUEL(ix)
    ld h, CAR_FUEL+1(ix)
    or a
    sbc hl, de
    jr nc, _bu_store
    ld hl, #0
_bu_store:
    ld CAR_FUEL(ix), l
    ld CAR_FUEL+1(ix), h
    ret

;; Compare one pair of neighbours of the order in each frame and swap them when the one
;; behind is ahead. Modified: AF,BC,DE,HL,IX,IY
rank_update:
    ld a, (rank_pos)
    inc a
    cp #(CAR_COUNT - 1)
    jr c, _ru_pair
    xor a
_ru_pair:
    ld (rank_pos), a
    ld hl, #order
    ld e, a
    ld d, #0
    add hl, de
    push hl
    ld a, (hl)
    inc hl
    ld c, (hl)
    push bc
    call car_ix
    pop bc
    push ix
    pop iy                       ;; IY = the car ahead in the order
    ld a, c
    call car_ix                  ;; IX = the next one
    pop hl
    ;; A finished car goes before the others, by its place
    push ix
    push iy
    pop ix
    call final_place
    pop ix
    ld c, a                      ;; C = that of the car ahead in the order
    call final_place
    or a
    ld b, a
    ld a, c
    jr z, _ru_racing
    or a
    jr z, _ru_swap
    cp b
    ret c                        ;; already in order
    jr _ru_swap
_ru_racing:
    or a
    ret nz
    ld a, CAR_LAP(ix)
    cp CAR_LAP(iy)
    ret c
    jr nz, _ru_swap
    call car_section
    ld c, a
    push ix
    push iy
    pop ix
    call car_section
    pop ix
    ld b, a
    ld a, c
    cp b
    ret c
    jr nz, _ru_swap
    ld a, CAR_ALONG(ix)          ;; on the same straight: clearly further along it
    add a, #RANK_MARGIN
    ret c
    cp CAR_ALONG(iy)
    ret nc
_ru_swap:
    ld a, (hl)
    inc hl
    ld c, (hl)
    ld (hl), a
    dec hl
    ld (hl), c
    ret

;; Out: A = section of the lap of the car of IX: 0 from the line to the corner after it,
;; then the other straights, wp_count from the last corner to the line. Modified: F
car_section:
    call line_straight
    jr z, _cs_line
    ld a, CAR_WP(ix)
    inc a
    ret
_cs_line:
    ld a, (line_x)
    cp CAR_X(ix)
    ld a, (wp_count)
    ret c                        ;; before the line
    xor a
    ret

;; Out: Z when the car of IX is on the straight of the line. Modified: AF
line_straight:
    ld a, (wp_count)
    dec a
    cp CAR_WP(ix)
    ret

;; Out: A = place of the car of IX at the end, 0 while it races: those that did not stop go
;; behind the rest. Modified: F
final_place:
    ld a, CAR_PLACE(ix)
    or a
    ret z
    inc CAR_STOPS(ix)
    dec CAR_STOPS(ix)
    ret nz
    add a, #CAR_COUNT
    ret

;; In: A = number of a car. Out: IX = its record. Modified: F,B,DE
car_ix:
    ld ix, #cars
    or a
    ret z
    ld b, a
    ld de, #CAR_SIZE
_ci_next:
    add ix, de
    djnz _ci_next
    ret

;; In: HL = list of solid boxes. Modified: AF,BC,DE,HL
boxes_draw:
    ld a, (hl)
    cp #PANEL_END
    ret z
    ld c, a                      ;; x
    inc hl
    ld e, (hl)                   ;; y
    inc hl
    push hl
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop hl
    ld c, (hl)                   ;; width
    inc hl
    ld b, (hl)                   ;; height
    inc hl
    ld a, (hl)                   ;; solid byte
    inc hl
    push hl
    call cpct_drawSolidBox_asm
    pop hl
    jr boxes_draw

;; Static part of the panel: solid boxes and texts of two tables.
;; Modified: AF,BC,DE,HL,IX,IY
panel_draw:
    call fwk_text_init
    ld hl, #panel_boxes
    call boxes_draw
    ld hl, #panel_texts
_pd_text:
    ld a, (hl)
    cp #PANEL_END
    ret z
    ld c, a
    inc hl
    ld e, (hl)
    inc hl
    push hl
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    pop iy                       ;; text
    push iy
    call fwk_text_draw
    pop hl
_pd_skip:
    ld a, (hl)
    inc hl
    or a
    jr nz, _pd_skip
    jr _pd_text

circuit_clear:
    PANEL_BOX 0, 0, 40, 158, GRASS_BYTE
    PANEL_BOX 40, 0, 40, 158, GRASS_BYTE
    .db PANEL_END
panel_boxes:
    PANEL_BOX 0, 158, 40, 1, PANEL_LINE
    PANEL_BOX 40, 158, 40, 1, PANEL_LINE
    PANEL_BOX 40, 160, 1, 39, PANEL_LINE
    PANEL_BOX 1, 161, 3, 9, TEAM_0
    .db PANEL_END
panel_texts:
    PANEL_TEXT 1, 174, ^/"FUEL"/
    PANEL_TEXT 1, 187, ^/"TYRE"/
    PANEL_TEXT 42, 174, ^/"BOX"/
    PANEL_TEXT 56, 174, ^/"TYRE"/
    PANEL_TEXT 69, 174, ^/"AERO"/
    .db PANEL_END

;; Place numbers, and everything else of the HUD to be drawn. Modified: AF,BC,DE,HL,IX,IY
hud_init:
    ld hl, #hud_drawn
    ld b, #HUD_ITEMS
_hi_item:
    ld (hl), #HUD_NONE
    inc hl
    djnz _hi_item
    ld iy, #hud_places
    ld c, #HUD_X
    ld hl, #HUD_CELL_Y
    call fwk_video_get_ptr
    jp fwk_text_draw

;; Check one item of the HUD in each frame and draw it if it has changed: the four
;; places and the title, unless a title is being written. Modified: AF,BC,DE,HL,IX,IY
hud_update:
    call hud_glyph
    ret nz
    ld a, (hud_item)
    inc a
    cp #HUD_ITEMS
    jr c, _hu_item
    xor a
_hu_item:
    ld (hud_item), a
    cp #CAR_COUNT
    jp z, hud_title
    cp #HUD_TYRE
    jp nc, hud_tyre
    cp #HUD_PUSH
    jp nc, hud_push
    cp #CAR_COUNT
    jp nc, hud_bar
    ld (hud_cell), a
    ld hl, #order
    call table_get
    ld c, a                      ;; C = number of the car in this place
    call car_ix
    call hud_lap
    add a, a
    add a, a
    or c
    call hud_changed
    ret z
    ;; Swatch of its team, and its lap
    ld a, c
    ld hl, #team_bytes
    call table_get
    push af
    ld hl, #HUD_CELL_Y
    ld a, #HUD_SWATCH
    call hud_ptr
    ex de, hl
    pop af
    push ix
    ld bc, #(HUD_SWATCH_H * 256 + HUD_SWATCH_W)
    call cpct_drawSolidBox_asm
    ld hl, #HUD_LAP_Y
    ld a, #HUD_SWATCH + HUD_SWATCH_W + 1
    call hud_ptr
    push hl
    ex de, hl
    xor a
    ld bc, #(HUD_DIGIT_H * 256 + HUD_DIGIT_W * 2)
    call cpct_drawSolidBox_asm
    pop hl
    pop ix
    push hl
    call hud_lap
    pop hl
    jp fwk_text_draw_small_u8

;; Box of one push mode: lit when it is the active one
hud_push:
    sub #HUD_PUSH
    ld c, a                      ;; C = mode
    ld a, (push_mode)
    sub c
    jr z, _hp_active
    ld a, #1
_hp_active:
    xor #1                       ;; 1 when active
    ld b, a
    call hud_changed
    ret z
    push bc
    call hud_push_x
    ld l, #HUD_PUSH_Y
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    pop bc
    push bc
    ld a, b
    or a
    ld a, #FUEL_BYTE
    jr nz, _hp_frame
    ld a, #FUEL_EMPTY_BYTE
_hp_frame:
    ld bc, #(HUD_PUSH_H * 256 + HUD_PUSH_W)
    call cpct_drawSolidBox_asm
    pop bc
    push bc
    ld a, b
    or a
    jr nz, _hp_text
    call hud_push_x
    inc c
    ld hl, #(HUD_PUSH_Y + 1)
    call fwk_video_get_ptr
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_PUSH_W - 2)
    call cpct_drawSolidBox_asm
_hp_text:
    pop bc
    push bc
    ld a, c                      ;; names of 4 characters and a 0
    add a, a
    add a, a
    add a, c
    ld e, a
    ld d, #0
    ld hl, #push_names
    add hl, de
    push hl
    call hud_push_x
    inc c
    ld hl, #(HUD_PUSH_Y + 1)
    call fwk_video_get_ptr
    pop iy
    pop bc
    jp fwk_text_draw

;; In: C = mode. Out: C = x of its box. Modified: AF
hud_push_x:
    ld a, c
    add a, a                     ;; * 12
    add a, c
    add a, a
    add a, a
    add a, #HUD_PUSH_X
    ld c, a
    ret

;; Fuel of the car in a place: a bar of HUD_BAR_W bytes, red when only one is left
hud_bar:
    ld ix, #cars                 ;; the player
    ld a, CAR_FUEL(ix)           ;; level, rounded up
    add a, #0xFF                 ;; carry when the low byte is not 0
    ld a, CAR_FUEL+1(ix)
    adc a, #0
    ld c, #0
_hb_level:
    or a
    jr z, _hb_got
    inc c
    ld hl, #fuel_bar
    sub (hl)
    jr nc, _hb_level
_hb_got:
    ld de, #(HUD_BAR_X * 256 + HUD_BAR_Y)
    ld hl, #(HUD_BAR_W * 256 + FUEL_BYTE)
    jp bar_draw

;; Letter and wear of the tyres of the player
hud_tyre:
    ld ix, #cars
    cp #HUD_BOX
    jr z, hud_box
    cp #HUD_NEXT
    jr z, hud_next_tyre
    cp #HUD_AERO
    jr z, hud_aero
    cp #HUD_TYRE
    jp nz, _ht_bar
    ld a, CAR_TYRE(ix)
    ld bc, #(HUD_TYRE_X * 256 + HUD_TYRE_Y)
hud_letter:
    push bc
    call hud_changed
    pop bc
    ret z
    ld hl, #tyre_letters
    call table_get
    ld (hud_char), a
    ld l, c
    ld h, #0
    ld c, b
    call fwk_video_get_ptr
    push hl
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_CHAR_W)
    call cpct_drawSolidBox_asm
    pop hl
    ld iy, #hud_char
    jp fwk_text_draw

hud_aero:
    ld a, CAR_AERO(ix)
    add a, #TYRES                ;; its letters follow those of the tyres
    ld bc, #(HUD_AERO_X * 256 + HUD_AERO_Y)
    jr hud_letter

hud_next_tyre:
    ld a, CAR_NEXT(ix)
    ld bc, #(HUD_NEXT_X * 256 + HUD_NEXT_Y)
    jr hud_letter

;; Whether the player asks for the pit, NO or YES, or has stopped already, OK
hud_box:
    ld a, CAR_BOX(ix)
    or a
    jr nz, _hx_value
    ld a, CAR_STOPS(ix)
    or a
    jr z, _hx_value
    ld a, #2
_hx_value:
    call hud_changed
    ret z
    ld c, a
    ld hl, #box_bytes
    call table_get
    push bc
    push af
    ld hl, #HUD_BOX_Y
    ld c, #HUD_BOX_X
    call fwk_video_get_ptr
    ex de, hl
    pop af
    ld bc, #(HUD_PUSH_H * 256 + HUD_BOX_W)
    call cpct_drawSolidBox_asm
    pop bc
    ld a, c
    add a, a
    add a, a
    ld e, a
    ld d, #0
    ld iy, #box_texts
    add iy, de
    ld hl, #(HUD_BOX_Y + 1)
    ld c, #HUD_BOX_X + 1
    call fwk_video_get_ptr
    jp fwk_text_draw

_ht_bar:
    ld a, #TYRE_LIFE
    sub CAR_WEAR+1(ix)
    ld c, a
    ld de, #(HUD_WEAR_X * 256 + HUD_WEAR_Y)
    ld hl, #(TYRE_LIFE * 256 + TYRE_BYTE)

;; Bar of the current item, red when only one byte is left.
;; In: C = level, D = x, E = y, H = width, L = solid byte. Modified: AF,BC,DE,HL
bar_draw:
    ld a, c
    cp h
    jr c, _bd_fits
    ld a, h
_bd_fits:
    ld c, a
    push de
    push hl
    call hud_changed
    pop hl
    pop de
    ret z
    push hl
    push bc
    ld c, d
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop bc
    pop hl
    ld a, c
    or a
    jr z, _bd_empty
    push hl
    push bc
    push de
    cp #2
    ld a, l
    jr nc, _bd_colour
    ld a, #FUEL_LOW_BYTE
_bd_colour:
    ld b, #HUD_BAR_H
    call cpct_drawSolidBox_asm
    pop de
    pop bc
    pop hl
_bd_empty:
    ld a, h
    sub c
    ret z
    ld l, c
    ld h, #0
    add hl, de
    ex de, hl
    ld c, a
    ld b, #HUD_BAR_H
    ld a, #FUEL_EMPTY_BYTE
    jp cpct_drawSolidBox_asm

;; LAP of the leader, FINISH from the chequered flag or PRESS ANY KEY before the race: noted here, written by hud_glyph
hud_title:
    ld a, (order)
    call car_ix
    call hud_lap
    ld c, a
    ld a, (waiting)
    or a
    jr z, _ht_race
    ld a, (fwk_system_frame_count)
    and #HUD_BLINK               ;; the message and the name of the circuit in turns
    ld a, #HUD_PRESS
    jr nz, _ht_lap
    ld a, (circuit_number)
    add a, #HUD_NAME
    jr _ht_lap
_ht_race:
    ld a, (finished)
    or a
    ld a, c
    jr z, _ht_lap
    ld a, #HUD_FINISH
_ht_lap:
    call hud_changed
    ret z
    ld hl, #hud_finish
    cp #HUD_FINISH
    jr z, _ht_start
    ld hl, #hud_press
    cp #HUD_PRESS
    jr z, _ht_start
    ld hl, (circuit_name)
    cp #HUD_NAME
    jr nc, _ht_start
    ld hl, #hud_lap_digits
    call two_digits
    ld hl, #hud_lap_text
_ht_start:
    ld (hud_next), hl
    ld a, #HUD_TITLE_X
    ld (hud_next_x), a
    ret

;; Write one character of the title: a whole one does not fit in a frame.
;; Out: Z when there was none left. Modified: AF,BC,DE,HL,IX,IY
hud_glyph:
    ld hl, (hud_next)
    ld a, (hl)
    or a
    ret z
    inc hl
    ld (hud_next), hl
    ld (hud_char), a
    ld a, (hud_next_x)
    ld c, a
    add a, #HUD_CHAR_W
    ld (hud_next_x), a
    ld hl, #HUD_TITLE_Y
    call fwk_video_get_ptr
    push hl
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_CHAR_W)
    call cpct_drawSolidBox_asm
    pop hl
    ld iy, #hud_char
    call fwk_text_draw
    or #1                        ;; NZ
    ret

;; Out: A = lap of the car of IX to show, 1 to 9. Modified: F
hud_lap:
    ld a, CAR_LAP(ix)
    or a
    jr nz, _hl_max
    inc a
_hl_max:
    cp #LAPS_MAX
    ret c
    ld a, #LAPS_MAX
    ret

;; Write A, 0 to 99, at HL as two characters, the first a space if 0. Modified: AF,BC
two_digits:
    ld b, #0x30
_2d_tens:
    sub #10
    jr c, _2d_units
    inc b
    jr _2d_tens
_2d_units:
    add a, #(10 + 0x30)
    ld c, a
    ld a, b
    cp #0x30
    jr nz, _2d_store
    ld a, #0x20
_2d_store:
    ld (hl), a
    inc hl
    ld (hl), c
    dec hl
    ret

;; In: A = new value of the current item. Out: Z when it is already drawn; it is noted
;; otherwise. Modified: F,DE,HL
hud_changed:
    push af
    ld a, (hud_item)
    ld e, a
    ld d, #0
    ld hl, #hud_drawn
    add hl, de
    pop af
    cp (hl)
    ld (hl), a
    ret

;; In: HL = y, A = x inside the cell hud_cell. Out: HL = screen address.
;; Modified: AF,C,DE
hud_ptr:
    ld c, a
    ld a, (hud_cell)
    add a, a                     ;; * HUD_CELL_W
    ld e, a
    add a, a
    add a, a
    add a, e
    add a, c
    add a, #HUD_X
    ld c, a
    jp fwk_video_get_ptr

;; Call HL with IX on every car. The routine may modify AF,BC,DE,HL,IY.
cars_each:
    ld (_ce_call + 1), hl
    ld ix, #cars
    ld b, #CAR_COUNT
_ce_next:
    push bc
_ce_call:
    call 0                       ;; address written above
    ld de, #CAR_SIZE
    add ix, de
    pop bc
    djnz _ce_next
    ret

;; Paint the boxes of the circuit, then its corners. Modified: AF,BC,DE,HL
track_draw:
    ld hl, (circuit_boxes)
    call boxes_draw
    ld hl, (circuit_corners)
_td_corner:
    ld a, (hl)
    or a
    ret z
    ld c, a                      ;; x
    inc hl
    ld e, (hl)                   ;; y
    inc hl
    push hl
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop hl
    ld c, (hl)                   ;; width
    inc hl
    ld b, (hl)                   ;; height
    inc hl
    ld a, (hl)
    inc hl
    push hl
    ld h, (hl)
    ld l, a                      ;; HL = tile
    call cpct_drawSprite_asm
    pop hl
    inc hl
    jr _td_corner

;; Draw the car of IX and wipe only the edges it uncovers, so it is never missing
;; from the screen. The sprites are opaque and cars never leave the asphalt nor
;; overlap. Modified: AF,BC,DE,HL
car_draw:
    ld l, CAR_X(ix)
    ld h, CAR_Y(ix)
    call car_ptr
    ld a, CAR_DIR(ix)
    ld CAR_DRAWN_DIR(ix), a
    add a, a                     ;; * 16, the bytes of a sprite (CAR_W * CAR_H)
    add a, a
    add a, a
    add a, a
    ld l, a
    ld h, #0
    push de
    ld e, CAR_SPRITES(ix)
    ld d, CAR_SPRITES+1(ix)
    add hl, de
    pop de
    ld bc, #(CAR_H * 256 + CAR_W)
    call cpct_drawSprite_asm

    ;; Column uncovered by a move of 1 byte
    ld a, CAR_X(ix)
    sub CAR_PREV_X(ix)
    jr z, _cw_rows
    ld l, CAR_PREV_X(ix)
    jp p, _cw_column             ;; moved right: the old first column
    ld a, l
    add a, #(CAR_W - 1)
    ld l, a
_cw_column:
    ld h, CAR_PREV_Y(ix)
    ld bc, #(CAR_H * 256 + 1)
    call wipe

    ;; Rows uncovered by a move of 1 or 2 lines
_cw_rows:
    ld a, CAR_Y(ix)
    sub CAR_PREV_Y(ix)
    jr z, _cw_done
    ld h, CAR_PREV_Y(ix)
    jp p, _cw_row                ;; moved down: the old first rows
    neg
    ld b, a
    ld a, h
    add a, #CAR_H
    sub b
    ld h, a
    ld a, b
_cw_row:
    ld b, a
    ld c, #CAR_W
    ld l, CAR_PREV_X(ix)
    call wipe
_cw_done:
    ld a, CAR_X(ix)
    ld CAR_PREV_X(ix), a
    ld a, CAR_Y(ix)
    ld CAR_PREV_Y(ix), a
    ret

;; Asphalt box, with the finish line where it covers it.
;; In: L = x, H = y, B = height, C = width. Modified: AF,BC,DE,HL
wipe:
    push hl
    push bc
    call car_ptr
    pop bc
    push bc
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    pop bc
    pop hl
    ld a, (line_x)
    sub l
    ret c
    cp c
    ret nc                       ;; the box does not reach the column of the line
    ld a, h
    cp #PIT_LINE_Y
    ret c                        ;; the rest of the track is above it
;; Chequered line, 1 byte wide. In: H = y, B = height. Modified: AF,BC,DE,HL
line_draw:
    ld a, (line_x)
    ld l, a
    push bc
    push hl
    call car_ptr
    pop hl
    pop bc
    ex de, hl                    ;; HL = screen address, D = y
_ld_row:
    ld a, d
    and #LINE_SQUARE
    ld a, #LINE_BYTE_0
    jr z, _ld_put
    ld a, #LINE_BYTE_1
_ld_put:
    ld (hl), a
    inc d
    ld a, h                      ;; next screen line
    add a, #8
    ld h, a
    jr nc, _ld_next
    ld a, l
    add a, #0x50
    ld l, a
    ld a, h
    adc a, #0xC0
    ld h, a
_ld_next:
    djnz _ld_row
    ret

;; In: L = x, H = y. Out: DE = screen address. Modified: AF,C,HL
car_ptr:
    ld c, l
    ld l, h
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    ret

;; Steer the car of IX along its lane and set its speed (lift and coast).
;; Modified: AF,BC,DE,HL,IY
car_drive:
    ld a, CAR_PIT(ix)
    or a
    jp nz, pit_drive
    call stop_speed
    or a
    jr nz, _cd_drive
    ld CAR_SPEED(ix), a          ;; parked
    ld CAR_STEPS(ix), a
    ld CAR_RES(ix), a
    ld CAR_DIR(ix), #DIR_WEST
    ret
_cd_drive:
    ld a, CAR_BOX(ix)
    or a
    call nz, pit_enter
    ld a, CAR_PIT(ix)
    or a
    jp nz, pit_drive
    ld a, CAR_WP(ix)
    ld hl, #wp_dir
    call table_get
    ld (main_dir), a
    ld a, CAR_WP(ix)
    add a, CAR_LANE(ix)
    ld hl, #wp_x
    call table_get
    ld e, CAR_X(ix)
    call axis_distance
    ld b, a                      ;; B = |dx|, C = its sign
    push bc
    ld a, CAR_WP(ix)
    add a, CAR_LANE(ix)
    ld hl, #wp_y
    call table_get
    ld e, CAR_Y(ix)
    call axis_distance
    ld d, a                      ;; D = |dy|, E = its sign
    ld e, c
    pop bc
    ld a, (main_dir)
    and #DIR_HORIZONTAL
    jr nz, _cd_horizontal
    ;; Vertical straight: along y, across x
    ld a, d
    ld (along), a
    ld a, e
    ld (along_s), a
    ld a, b
    jr _cd_cross
_cd_horizontal:
    ld a, b                      ;; a byte is 4 lines wide
    cp #X_FAR
    ld h, #DIST_MAX
    jr nc, _cd_far
    add a, a
    add a, a
    add a, #X_CENTRE
    ld h, a
    ld a, CAR_X_FRAC(ix)         ;; and the fraction, in lines
    rlca
    rlca
    and #3
    ld l, a
    ld a, (main_dir)
    cp #DIR_WEST
    ld a, h
    jr z, _cd_west
    dec a                        ;; the fraction is rounded down
    sub l                        ;; 4 * |dx| + 1 - fraction
    jr nc, _cd_along
    xor a
    jr _cd_along
_cd_west:
    add a, l                     ;; 4 * |dx| - 2 + fraction
    sub #(X_CENTRE * 2)
    jr nc, _cd_along
    xor a
    jr _cd_along
_cd_far:
    ld a, h
_cd_along:
    ld (along), a
    ld a, c
    ld (along_s), a
    ld c, e
    ld a, d
    srl a                        ;; one line off is on the lane: diagonal steps are
                                 ;; longer than a line and would jump over it
_cd_cross:
    ld (cross), a
    ld a, c
    ld (cross_s), a
    ld a, (cross)
    or a
    jr nz, _cd_shifting
    ld CAR_SHIFT(ix), a
_cd_shifting:

    ;; The target is passed when it is on the wrong side of the car
    ld a, (main_dir)
    or a
    jr z, _cd_backwards
    cp #DIR_WEST
    ld a, #0
    jr nz, _cd_side
_cd_backwards:
    ld a, #1
_cd_side:
    ld hl, #along_s
    xor (hl)
    ld a, (along)
    jr z, _cd_dist
    xor a
_cd_dist:
    ld CAR_DIST(ix), a
    ld c, a
    ld a, CAR_SPEED(ix)
    add a, #(SPEED_STEP / 2)     ;; to the nearest step
    rrca
    rrca
    rrca
    rrca
    and #0x0F
    ld hl, #turn_dist
    call table_get
    ld b, a
    ld a, c
    cp b
    jr nc, _cd_speed
    ld a, CAR_WP(ix)
    inc a
    ld hl, #wp_count
    cp (hl)
    jr c, _cd_store_wp
    call new_form
    xor a
_cd_store_wp:
    ld CAR_WP(ix), a
    ld CAR_FROM(ix), #0
    ld CAR_TURN(ix), #TURN_STEPS
    jp car_drive                 ;; turn in this frame, so as not to run wide

_cd_speed:
    push af
    call car_along
    pop af
    inc CAR_FROM(ix)
    dec CAR_FROM(ix)
    jr nz, _cd_lift_zone
    ld CAR_FROM(ix), a
_cd_lift_zone:
    ld c, a
    ld a, CAR_TURN(ix)
    or a
    ld a, #0
    ld (coasting), a
    ld a, CAR_WP(ix)
    jr nz, _cd_turning
    ld a, c
    cp #LIFT_DIST
    ld a, CAR_WP(ix)
    jr c, _cd_corner             ;; it brakes
    ld a, #LIFT_DIST
    add a, CAR_LIFT(ix)
    ld b, a
    ld a, c
    cp b
    ld a, #DIST_MAX
    jr nc, _cd_limit             ;; the corner ahead is still far
    ;; Lift and coast: no throttle, and the speed falls slowly to COAST_FLOOR or that of
    ;; the corner, whichever is lower; there it is held
    ld a, CAR_WP(ix)
    call corner_limit
    cp #COAST_FLOOR
    jr c, _cd_floor
    ld a, #COAST_FLOOR
_cd_floor:
    ld b, a
    cp CAR_SPEED(ix)
    jr nc, _cd_limit
    ld a, #1
    ld (coasting), a
    ld a, CAR_SPEED(ix)
    sub #COAST_STEP
    cp b
    jr nc, _cd_limit
    ld a, b
    jr _cd_limit
_cd_turning:
    or a                         ;; in the arc only the corner it is in counts
    jr nz, _cd_previous
    ld a, (wp_count)
_cd_previous:
    dec a
_cd_corner:
    call corner_limit
_cd_limit:
    ld (limit), a
    call top_speed
    ld (pace), a
    call traffic
    ld a, (pace)
    ld CAR_PACE(ix), a
    ld hl, #limit
    cp (hl)
    jr c, _cd_target
    ld a, (hl)
_cd_target:
    ld c, a
    call stop_speed
    cp c
    jr c, _cd_stop
    ld a, c
_cd_stop:
    cp CAR_SPEED(ix)
    jr z, _cd_cruise
    jr c, _cd_lift
    ld c, a
    ld a, CAR_TURN(ix)           ;; no acceleration in the arc
    or a
    jr nz, _cd_cruise
    ld a, (fwk_system_frame_count)
    and CAR_EXIT(ix)
    jr nz, _cd_cruise
    ld a, CAR_SPEED(ix)
    add a, #SPEED_STEP
    cp c
    jr c, _cd_faster
    ld a, c
_cd_faster:
    ld CAR_SPEED(ix), a
    ld b, #BURN_ACCEL
    call burn
    jr _cd_pass
_cd_cruise:
    ld a, (coasting)
    or a
    jr nz, _cd_pass              ;; off the throttle
    ld b, #0
    call burn
    jr _cd_pass
_cd_lift:
    ld c, a
    ld a, CAR_SPEED(ix)
    sub #SPEED_STEP
    jr c, _cd_slowest
    cp c
    jr nc, _cd_slower
_cd_slowest:
    ld a, c
_cd_slower:
    ld CAR_SPEED(ix), a
_cd_pass:
    ld a, CAR_SPEED(ix)          ;; whole steps of this frame; the rest is kept for the next
    add a, CAR_RES(ix)
    ld b, a
    and #(SPEED_STEP - 1)
    ld CAR_RES(ix), a
    ld a, b
    rrca
    rrca
    rrca
    rrca
    and #0x0F
    ld CAR_STEPS(ix), a
    call overtake

    ;; In the arc of a corner: one heading every TURN_HOLD steps, towards the straight
    ld a, CAR_TURN(ix)
    or a
    jr z, _cd_wanted
    call tyre_wear
    ld a, CAR_TURN(ix)
    ld c, #0
_cd_arc:
    inc c                        ;; C = headings the straight is still away from
    sub #TURN_HOLD
    jr z, _cd_arc_end
    jr nc, _cd_arc
_cd_arc_end:
    ld a, CAR_TURN(ix)
    sub CAR_STEPS(ix)
    jr c, _cd_arc_over
    cp CAR_STEPS(ix)             ;; less than a frame left: do not run wide for it
    jr c, _cd_arc_over
    cp #TURN_LAST
    jr nc, _cd_arc_left
    ld b, a                      ;; nor when it is already on its lane
    ld a, (cross)
    or a
    ld a, b
    jr nz, _cd_arc_left
_cd_arc_over:
    xor a
_cd_arc_left:
    ld CAR_TURN(ix), a
    ld a, (main_dir)
    sub CAR_DIR(ix)
    and #DIR_MASK
    cp #DIR_LEFT_FROM
    jr c, _cd_arc_right
    neg
    and #DIR_MASK
_cd_arc_right:
    cp c
    ret z
    ret c
    ld a, (main_dir)
    jr _cd_turn
_cd_wanted:
    ;; Wanted direction: along the straight, or diagonal while off the lane
    ld a, (cross)
    or a
    ld a, (main_dir)
    jr z, _cd_turn
    srl a
    ld hl, #cross_s
    add a, (hl)
    ld hl, #diag_dir
    call table_get
    ld b, a
    ld a, (cross)
    cp #CROSS_FAR
    ld a, b
    jr nc, _cd_turn
    ld a, (main_dir)             ;; one heading from the straight, on the side of B
    ld c, a
    ld a, b
    sub c
    and #DIR_MASK
    cp #DIR_LEFT_FROM
    ld a, c
    jr c, _cd_gentle_right
    dec a
    and #DIR_MASK
    jr _cd_turn
_cd_gentle_right:
    inc a
_cd_turn:
    sub CAR_DIR(ix)
    and #DIR_MASK                ;; sixteenths of a turn clockwise
    ret z
    cp #DIR_LEFT_FROM
    ld a, CAR_DIR(ix)
    jr c, _cd_right
    sub #2
_cd_right:
    inc a
    and #DIR_MASK
    ld CAR_DIR(ix), a
    ret

;; Out: carry set when the car of IY is in the pit, out of the way of the rest.
;; Modified: AF
in_pit:
    ld a, CAR_PIT(iy)
    or a
    ret z
    cp #PIT_MERGE
    jr z, _ip_counts             ;; coming out
    cp #PIT_IN
    scf
    ret nz
    ld a, CAR_Y(iy)              ;; going in, until it leaves the lane
    cp #PIT_OFF_Y
    ret
_ip_counts:
    or a
    ret

;; The car of IX asks for the pit: go in when it is at the entry on the right lane, unless
;; another car is in it or the leader is on the last lap. Modified: AF,BC,DE,HL,IY
pit_enter:
    call line_straight
    ret nz
    ld a, CAR_LANE(ix)
    or CAR_SHIFT(ix)
    or CAR_TURN(ix)
    or CAR_PLACE(ix)
    ret nz
    ld a, (pit_end)
    sub #3
    cp CAR_X(ix)
    ret nz
    ld a, (finished)
    or a
    ret nz
    ld iy, #cars
    ld b, #CAR_COUNT
    ld de, #CAR_SIZE
_pe_car:
    ld a, (race_laps)
    cp CAR_LAP(iy)
    ret z
    ld a, CAR_PIT(iy)
    dec a                        ;; PIT_IN or PIT_LANE near the entry
    cp #PIT_LANE
    jr nc, _pe_next
    ld a, (pit_end)
    sub #PIT_GAP
    cp CAR_X(iy)
    ret c
_pe_next:
    add iy, de
    djnz _pe_car
    ld CAR_PIT(ix), #PIT_IN
    ret

;; Drive the car of IX through the pit by its state. Modified: AF,BC,DE,HL,IY
pit_drive:
    ld a, CAR_X(ix)              ;; as car_along does on the straight of the line
    ld b, a
    add a, a
    add a, b
    ld CAR_ALONG(ix), a
    ld CAR_SHIFT(ix), #0
    ld a, (finished)             ;; the flag has fallen: beyond the line its race ends here,
    or a                         ;; wherever it is, as it may be behind one that waits
    jr z, _pi_state
    ld a, CAR_PIT(ix)
    cp #PIT_MERGE
    jr z, _pi_state
    ld a, CAR_PLACE(ix)
    or a
    jr nz, _pi_state
    ld a, (line_x)
    cp CAR_X(ix)
    call nc, _ls_flag
_pi_state:
    ld a, CAR_PIT(ix)
    dec a
    jr z, _pi_in
    dec a
    jr z, _pi_lane
    dec a
    jp z, _pi_up
    dec a
    jp z, _pi_stop
    dec a
    jp z, _pi_down
    dec a
    jp z, _pi_out
    ;; PIT_MERGE: to the left, then down to the right lane
    ld CAR_SHIFT(ix), #1
    ld a, CAR_Y(ix)
    cp #PIT_LANE_Y
    jr nz, _pi_diagonal
    ld a, (pit_x)
    add a, #5
    cp CAR_X(ix)
    ld c, #DIR_WEST
    jp c, _pi_go
_pi_diagonal:
    ld a, CAR_Y(ix)
    cp #RIGHT_LANE_Y
    ld c, #DIR_SW
    jp c, _pi_go
    ld CAR_Y(ix), #RIGHT_LANE_Y  ;; on the right lane again
    ld CAR_Y_FRAC(ix), #0x80
    ld CAR_DIR(ix), #DIR_WEST
    xor a
    ld CAR_PIT(ix), a
    ld CAR_SHIFT(ix), a
    ld CAR_FROM(ix), a
    jp car_drive

_pi_in:
    ld a, CAR_Y(ix)
    cp #(PIT_LANE_Y + 1)
    jr c, _pi_arrived
    ld a, CAR_SPEED(ix)          ;; braking to the limit of the pit
    sub #SPEED_STEP
    jr c, _pi_slow
    cp #PIT_SPEED
    jr nc, _pi_brake
_pi_slow:
    ld a, #PIT_SPEED
_pi_brake:
    ld c, #DIR_NW
    jp _pi_speed
_pi_arrived:
    ld CAR_Y(ix), #PIT_LANE_Y
    ld CAR_Y_FRAC(ix), #0x80
    ld CAR_PIT(ix), #PIT_LANE
_pi_lane:
    call pit_place
    cp CAR_X(ix)
    jr nc, _pi_there
    call pit_blocked
    jp c, _pi_wait
    ld c, #DIR_WEST
    jp _pi_go
_pi_there:
    ld CAR_PIT(ix), #PIT_UP
_pi_up:
    ld a, #PIT_GARAGE_Y
    cp CAR_Y(ix)
    ld c, #DIR_N
    jp c, _pi_go
    ld CAR_PIT(ix), #PIT_STOP
    ld CAR_TIMER(ix), #PIT_TIME
_pi_stop:
    ld a, CAR_TIMER(ix)
    or a
    jr z, _pi_ready
    dec CAR_TIMER(ix)
    jp nz, _pi_wait
    ld a, CAR_NEXT(ix)
    call tyre_set
    inc CAR_STOPS(ix)
    ld CAR_BOX(ix), #0
_pi_ready:
    call pit_lane_clear
    jp c, _pi_wait
    ld CAR_PIT(ix), #PIT_DOWN
_pi_down:
    ld a, CAR_Y(ix)
    cp #PIT_LANE_Y
    ld c, #DIR_S
    jp c, _pi_go
    ld CAR_Y(ix), #PIT_LANE_Y
    ld CAR_Y_FRAC(ix), #0x80
    ld CAR_PIT(ix), #PIT_OUT
_pi_out:
    ld a, (pit_x)
    add a, #6
    cp CAR_X(ix)
    jr nc, _pi_exit
    call pit_blocked
    jp c, _pi_wait
    ld c, #DIR_WEST
    jp _pi_go
_pi_exit:
    ld a, (finished)             ;; the race is over: it stays here
    or a
    jr nz, _pi_wait
_pi_merge:
    call merge_clear
    jr c, _pi_wait
    ld CAR_PIT(ix), #PIT_MERGE
    ld c, #DIR_WEST
_pi_go:
    ld a, #PIT_SPEED
_pi_speed:
    ld CAR_DIR(ix), c
    ld CAR_SPEED(ix), a
    rrca
    rrca
    rrca
    rrca
    and #0x0F
    ld CAR_STEPS(ix), a
    ret
_pi_wait:
    xor a
    ld CAR_SPEED(ix), a
    ld CAR_STEPS(ix), a
    ld CAR_DIR(ix), #DIR_WEST
    ret

;; Out: A = x of the garage of the car of IX. Modified: F,DE,HL
pit_place:
    push ix
    pop hl
    ld de, #cars
    or a
    sbc hl, de
    ld de, #CAR_SIZE
    ld a, #-1
_pp_next:
    inc a
    or a
    sbc hl, de
    jr nc, _pp_next
    ld hl, #pit_places
    jp table_get

;; Run over the cars in the lane of the pit. Out: carry set when one is ahead of that of IX
;; by PIT_NEAR bytes or less. Modified: AF,BC,DE,IY
pit_blocked:
    ld c, #PIT_NEAR
    ld d, #0
    jr pit_scan
;; Out: carry set when the lane is not clear in front of the garage of IX.
pit_lane_clear:
    ld c, #PIT_NEAR
    ld d, #PIT_NEAR + 2
;; In: C = bytes ahead (left), D = behind
pit_scan:
    ld iy, #cars
    ld b, #CAR_COUNT
_ps_car:
    ld a, CAR_PIT(iy)
    or a
    jr z, _ps_next
    ld a, CAR_Y(iy)              ;; in its garage it does not count, nor IX in its own
    cp #PIT_AWAY_Y
    jr c, _ps_next
    push bc
    push de
    push ix
    pop hl
    push iy
    pop de
    or a
    sbc hl, de
    pop de
    pop bc
    jr z, _ps_next
    ld a, CAR_X(ix)
    sub CAR_X(iy)
    jr c, _ps_behind
    cp c
    ret c
    jr z, _ps_blocked
    jr _ps_next
_ps_behind:
    neg
    cp d
    ret c
_ps_next:
    push de
    ld de, #CAR_SIZE
    add iy, de
    pop de
    djnz _ps_car
    or a
    ret
_ps_blocked:
    scf
    ret

;; Out: carry set when a car comes down the right lane, so that that of IX may not merge.
;; Modified: AF,BC,DE,IY
merge_clear:
    ld iy, #cars
    ld b, #CAR_COUNT
    ld de, #CAR_SIZE
_mc_car:
    ld a, CAR_PIT(iy)
    or a
    jr z, _mc_racing
    cp #PIT_MERGE
    jr z, _mc_near
    jr _mc_next
_mc_racing:
    ld a, (wp_count)
    dec a
    cp CAR_WP(iy)
    jr nz, _mc_next
    ld a, CAR_LANE(iy)
    sub CAR_SHIFT(iy)            ;; 0, or it is changing lane
    jr z, _mc_near
    ld a, CAR_SHIFT(iy)
    or a
    jr z, _mc_next
_mc_near:
    ld a, CAR_X(iy)
    add a, #MERGE_AHEAD
    sub CAR_X(ix)
    jr c, _mc_next
    cp #(MERGE_AHEAD + MERGE_BEHIND)
    ret c
_mc_next:
    add iy, de
    djnz _mc_car
    or a
    ret

;; The rivals ask for the pit on the lap they planned; nobody does in practice.
;; Modified: AF
pit_plan:
    ld a, CAR_AUTO(ix)
    or a
    ret z
    ld a, (race_laps)
    cp #PRACTICE
    ret z
    ld a, CAR_STOPS(ix)
    or a
    ret nz
    ld a, CAR_LAP(ix)
    cp CAR_PIT_LAP(ix)
    ret c
    ld CAR_BOX(ix), #1
    ret

;; Note how far along its straight the car of IX is, the same for every lane: lines on the
;; vertical ones and 3 a byte on the others, so as to fit in a byte; less is further.
;; Modified: AF,B
car_along:
    ld a, (main_dir)
    and #DIR_HORIZONTAL
    jr z, _ca_vertical
    ld a, CAR_X(ix)
    ld b, a
    add a, a
    add a, b
    ld b, a
    ld a, (main_dir)
    cp #DIR_WEST
    ld a, b
    jr z, _ca_store
    cpl
    jr _ca_store
_ca_vertical:
    ld a, (main_dir)
    or a
    ld a, CAR_Y(ix)
    jr z, _ca_store
    cpl
_ca_store:
    ld CAR_ALONG(ix), a
    ret

;; Change lane when a slower car sets the pace, the straight is long enough and a
;; lane next to it is clear; the right one first. Modified: AF,BC,DE,HL,IY
overtake:
    ld a, CAR_PLACE(ix)
    or a
    ret nz
    ld a, CAR_DIST(ix)
    cp #PASS_DIST
    ret c
    ld b, a
    ld a, CAR_FROM(ix)
    sub b
    cp #LEAVE_DIST
    ret c
    ld a, (cross)
    or CAR_SHIFT(ix)
    ret nz
    ld a, (main_dir)
    cp CAR_DIR(ix)
    ret nz                       ;; still leaving the corner
    ld a, #RETURN_DIST
    ld (clear), a
    ld a, CAR_BOX(ix)
    or a
    jr nz, _ov_pit
    ld a, (follows)
    or a
    jr z, _ov_return
    ld a, (pace)
    add a, #PASS_GAIN            ;; not for a trifle
    cp CAR_TOP(ix)
    ret nc                       ;; it is not slower
    ld a, #CLEAR_DIST
    ld (clear), a
    ld a, CAR_LANE(ix)
    cp #LANE_RIGHT
    jr z, _ov_left
    sub #LANE_STEP
    call lane_try
    ret nc
_ov_left:
    ld a, CAR_LANE(ix)
    cp #LANE_LEFT
    ret z
    add a, #LANE_STEP
    jr lane_try

;; Nobody ahead and no slipstream left: drift back to the right lane, where cars
;; meet again.
_ov_return:
    ld a, CAR_SLIP(ix)
    or a
    ret nz
_ov_pit:                         ;; the pit is on the right
    ld a, CAR_LANE(ix)
    sub #LANE_STEP
    ret c
;; Move the car of IX to lane A, next to its own, if it is clear.
;; Out: carry set when it is not, or when the straight is too short there. Modified: AF,BC,DE,HL,IY
lane_try:
    ld (try_lane), a
    ;; The corner may be nearer in that lane
    ld a, CAR_WP(ix)
    ld hl, #lane_length
    call table_get
    ld e, a                      ;; E = how much longer the straight gets to the left
    ld a, (try_lane)
    cp CAR_LANE(ix)
    ld a, e
    jr nc, _lt_length
    neg                          ;; to the right
_lt_length:
    bit 7, a
    jr z, _lt_room
    add a, CAR_DIST(ix)          ;; >= PASS_DIST: it does not go below 0
    cp #PASS_DIST
    ret c
_lt_room:
    ld iy, #cars
    ld b, #CAR_COUNT
_lt_car:
    push bc
    push ix
    pop de
    push iy
    pop hl
    or a
    sbc hl, de
    jr z, _lt_next               ;; itself
    call in_pit
    jr c, _lt_next
    ld a, CAR_SHIFT(iy)
    or a
    jr nz, _lt_near
    ld a, (try_lane)
    cp CAR_LANE(iy)
    jr nz, _lt_next
_lt_near:
    call gap
    ld hl, #clear
    cp (hl)
    jr nc, _lt_next
    pop bc                       ;; carry set
    ret
_lt_next:
    ld de, #CAR_SIZE
    add iy, de
    pop bc
    djnz _lt_car
    ld a, (try_lane)
    ld CAR_LANE(ix), a
    ld CAR_SHIFT(ix), #1
    or a                         ;; carry clear
    ret

;; In: IX, IY = cars. Out: A = gap in lines, 4*|dx| + |dy|, saturated.
;; Modified: F,BC,DE
gap:
    ld a, CAR_X(iy)
    ld e, CAR_X(ix)
    call axis_distance
    add a, a
    jr c, _gap_far
    add a, a
    jr c, _gap_far
    ld b, a
    ld a, CAR_Y(iy)
    ld e, CAR_Y(ix)
    call axis_distance
    add a, b
    ret nc
_gap_far:
    ld a, #DIST_MAX
    ret

;; Out: A = CAR_TOP of the car of IX, updated. Counts its slipstream down.
;; Modified: F,B
top_speed:
    ld a, CAR_MAX(ix)
    add a, CAR_FORM(ix)
    add a, CAR_PUSH(ix)
    add a, CAR_DRAG(ix)
    inc CAR_SLIP(ix)
    dec CAR_SLIP(ix)
    jr z, _ts_min
    dec CAR_SLIP(ix)
    add a, #SLIP_GAIN
_ts_min:
    ld b, a
    ld a, CAR_FUEL(ix)
    or CAR_FUEL+1(ix)
    ld a, b
    jr nz, _ts_fuel
    ld a, #MIN_SPEED             ;; the tank is empty
_ts_fuel:
    cp #MIN_SPEED
    jr nc, _ts_store
    ld a, #MIN_SPEED
_ts_store:
    ld CAR_TOP(ix), a
    ret

;; Roll the form of the car of IX for a lap: -1 and 1 with odds 1/4 each.
;; Modified: AF,B
new_form:
    call rand_next
    ld CAR_FORM(ix), #0
    and #3
    ret z
    dec a
    jr z, _nf_slow
    dec a
    ret nz
    ld CAR_FORM(ix), #FORM_STEP
    ret
_nf_slow:
    ld CAR_FORM(ix), #-FORM_STEP
    ret

;; Out: A = next random number. Modified: F
rand_next:
    push bc
    ld a, (rand)
    ld b, #RAND_STEPS
_rn_step:
    add a, a
    jr nc, _rn_next
    xor #RAND_TAPS
_rn_next:
    djnz _rn_step
    ld (rand), a
    pop bc
    ret

;; Set the aerodynamics A of the car of IX. Modified: AF,DE,HL
aero_set:
    ld CAR_AERO(ix), a
    add a, a
    ld e, a
    ld d, #0
    ld hl, #aero_table
    add hl, de
    ld a, (hl)
    ld CAR_DRAG(ix), a
    inc hl
    ld a, (hl)
    ld CAR_DOWN(ix), a
    ret

;; Put new tyres of compound A on the car of IX. Modified: AF,DE,HL
tyre_set:
    ld CAR_TYRE(ix), a
    ld hl, #tyre_grip
    call table_get
    ld CAR_GRIP(ix), a
    xor a
    ld CAR_WEAR(ix), a
    ld CAR_WEAR+1(ix), a
    ret

;; Wear the tyres of the car of IX, in the arc of a corner: every 256 units cost one
;; sixteenth of a step of grip. Modified: AF,B,DE,HL
tyre_wear:
    ld a, CAR_TYRE(ix)
    ld hl, #tyre_rate
    call table_get
    add a, CAR_HARD(ix)
    ld e, a
    ld d, #0
    ld l, CAR_WEAR(ix)
    ld h, CAR_WEAR+1(ix)
    add hl, de
    ld a, h
    cp #TYRE_LIFE
    jr c, _tw_store
    ld hl, #(TYRE_LIFE * 256)
_tw_store:
    ld CAR_WEAR(ix), l
    ld CAR_WEAR+1(ix), h
    ld b, h
    ld a, CAR_TYRE(ix)
    ld hl, #tyre_grip
    call table_get
    sub b
    ld CAR_GRIP(ix), a
    ret

;; In: A = waypoint. Out: A = top speed of the car of IX through its corner, by its tyres;
;; they do not count in practice. Modified: F,DE,HL
corner_limit:
    ld hl, #corner_speed
    call table_get
    ld e, a
    ld a, (race_laps)
    cp #PRACTICE
    ld a, e
    ret z
    add a, CAR_GRIP(ix)
    add a, CAR_DOWN(ix)
    cp #MIN_SPEED
    ret nc
    ld a, #MIN_SPEED
    ret

;; Lower pace, and limit when very close, to those of the cars ahead of IX.
;; Modified: AF,BC,DE,HL,IY
traffic:
    xor a
    ld (follows), a
    ld a, CAR_FOLLOW(ix)
    ld (gap_min), a
    ld CAR_FOLLOW(ix), #FOLLOW_DIST
    ld iy, #cars
    ld b, #CAR_COUNT
_tr_car:
    push bc
    call in_pit
    jp c, _tr_skip
    ld a, CAR_SPEED(iy)          ;; a parked car is out of the way: the next ones stop
    or a                         ;; behind it
    jr z, _tr_skip
    ;; Ahead when it drives to the next waypoint, or to the same one from nearer.
    ;; The car itself is neither.
    ld a, CAR_WP(ix)
    cp CAR_WP(iy)
    jr z, _tr_same
    inc a
    ld hl, #wp_count
    cp (hl)
    jr c, _tr_next
    xor a
_tr_next:
    cp CAR_WP(iy)
    jr nz, _tr_skip
    jr _tr_ahead
_tr_same:
    ld a, CAR_ALONG(iy)
    cp CAR_ALONG(ix)
    jr nc, _tr_skip
_tr_ahead:
    ;; A car in the other lane is not in the way, unless one of the two is changing
    ld a, CAR_LANE(iy)
    cp CAR_LANE(ix)
    jr z, _tr_gap
    ld a, CAR_SHIFT(iy)
    or CAR_SHIFT(ix)
    jr z, _tr_skip
_tr_gap:
    call gap
    cp #SLIP_DIST
    jr nc, _tr_skip
    ld CAR_SLIP(ix), #SLIP_TIME
    ld hl, #gap_min
    cp (hl)
    jr nc, _tr_skip
    ld CAR_FOLLOW(ix), #RELEASE_DIST
    ld hl, #follows
    ld (hl), #1
    ld c, a                      ;; gap
    ld a, (pace)
    cp CAR_PACE(iy)
    jr c, _tr_pace_ok
    ld a, CAR_PACE(iy)
    ld (pace), a
_tr_pace_ok:
    ld a, c
    cp #CLOSE_DIST
    jr nc, _tr_skip
    cp #NEAR_DIST
    ld a, CAR_SPEED(iy)
    jr nc, _tr_limit
    sub #SPEED_STEP              ;; too near to turn behind it: open the gap
    jr c, _tr_slowest
    cp #MIN_SPEED
    jr nc, _tr_limit
_tr_slowest:
    ld a, #MIN_SPEED
_tr_limit:
    ld hl, #limit
    cp (hl)
    jr nc, _tr_skip
    ld (hl), a
_tr_skip:
    ld de, #CAR_SIZE
    add iy, de
    pop bc
    dec b
    jp nz, _tr_car
    ret

;; In: HL = table, A = index. Out: A = entry. Modified: F,DE,HL
table_get:
    ld e, a
    ld d, #0
    add hl, de
    ld a, (hl)
    ret

;; In: A = target, E = position. Out: A = |target - position|,
;; C = 1 when the target is the smaller one. Unsigned, so any distance is valid.
axis_distance:
    ld c, #0
    sub e
    ret nc
    neg
    inc c
    ret

;; Out: A = top speed of the car of IX to stop at its place beyond the line, 0 there,
;; DIST_MAX while it races. Modified: F,DE
stop_speed:
    ld a, CAR_PLACE(ix)
    or a
    ld e, a
    ld a, #DIST_MAX
    ret z
    ld a, (line_x)
    sub #STOP_X
    ld d, a
    ld a, e                      ;; STOP_STEP = 4
    add a, a
    add a, a
    add a, d
    ld e, a
    ld a, CAR_X(ix)
    sub e
    jr c, _ss_there
    ret z
    cp #4
    jr nc, _ss_far
    rrca                         ;; * 32, 2 steps more for each byte
    rrca
    rrca
    ret
_ss_far:                         ;; 4 bytes or more: no limit yet
    ld a, #DIST_MAX
    ret
_ss_there:
    xor a
    ret

;; Move the car of IX CAR_STEPS steps along CAR_DIR. Modified: AF,BC,DE,HL
car_move:
    ld a, CAR_STEPS(ix)
    or a
    ret z
    ld hl, #vel_x
    call velocity
    ld l, CAR_X_FRAC(ix)
    ld h, CAR_X(ix)
    call advance
    ld CAR_X_FRAC(ix), l
    ld CAR_X(ix), h
    ld hl, #vel_y
    call velocity
    ld l, CAR_Y_FRAC(ix)
    ld h, CAR_Y(ix)
    call advance
    ld CAR_Y_FRAC(ix), l
    ld CAR_Y(ix), h
    ret

;; In: HL = velocity table. Out: BC = entry of CAR_DIR. Modified: AF,DE,HL
velocity:
    ld a, CAR_DIR(ix)
    add a, a
    ld e, a
    ld d, #0
    add hl, de
    ld c, (hl)
    inc hl
    ld b, (hl)
    ret

;; In: HL = position, BC = velocity. Out: HL moved. Modified: AF
advance:
    ld a, CAR_STEPS(ix)
_ad_step:
    add hl, bc
    dec a
    jr nz, _ad_step
    ret
