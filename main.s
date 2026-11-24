.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _DATA

cars:: .ds CAR_COUNT * CAR_SIZE  ;; copied from grid at the start of a race
order:: .ds CAR_COUNT            ;; numbers of the cars from first to last
finished:: .db 0                 ;; cars that have seen the chequered flag
waiting:: .db 0                  ;; WAIT_RELEASE or WAIT_PRESS before a race, 0 in it
race_laps:: .db RACE_LAPS
result_time:: .db 0              ;; frames left of the result, once all have finished
rank_pos: .db 0                  ;; place compared with the next one in this frame
hud_item: .db 0                  ;; item of the HUD checked in this frame
hud_lap_text: .ascii "   LAP "
hud_lap_digit: .ascii "1"
    .ascii "/"
    .db 0x30 + RACE_LAPS
    .asciz "   "
hud_next: .dw hud_none           ;; next character of the title
hud_next_x: .db 0
hud_char: .db 0                  ;; string of one character
hud_none: .db 0
hud_cell: .db 0                  ;; cell of the item being drawn
hud_drawn:: .ds HUD_ITEMS        ;; what each one shows, HUD_NONE when nothing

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
rand:     .db RAND_SEED
pace:     .db 0                  ;; cruising speed for this frame

.area _CODE

;; Starting grid, in order: two staggered columns, with the length of a car between each
;; one and the next. The first has its nose on the line, on the inside of the first corner.
;; Cars of a column are 48 lines apart, more than FOLLOW_DIST.
grid:
    CAR GRID_X_1, 156, LANE_RIGHT, 4, 0, 8, 0
    CAR GRID_X_2, 184, LANE_LEFT, 4, 1, 0, 1
    CAR GRID_X_3, 156, LANE_RIGHT, 4, 2, 8, 0
    CAR GRID_X_4, 184, LANE_LEFT, 4, 3, 0, 1

;; One waypoint per corner for each lane: the line of a car driving on the right
;; of the straights, in the middle and on the left. The lines never cross, so cars can go
;; side by side through corners.
wp_x::
    .db 10, 24, 24, 53, 53, 67, 67, 10
    .db 6, 28, 28, 49, 49, 71, 71, 6
    .db 2, 32, 32, 45, 45, 75, 75, 2
wp_y::
    .db 32, 32, 108, 108, 32, 32, 156, 156
    .db 18, 18, 94, 94, 18, 18, 170, 170
    .db 4, 4, 80, 80, 4, 4, 184, 184

;; Direction of the straight that ends at each waypoint
wp_dir:: .db 0, 4, 8, 4, 0, 4, 8, 12


;; Lines the straight of each waypoint is longer by in each lane to the left
lane_length:: .db 14, 16, -14, -16, 14, 16, 14, 16

;; Fuel burned in a frame at each speed, half its square: going slower saves
burn_rate:: .db 0, 1, 2, 5, 8, 13, 18, 25, 32

;; Top speed through the corner of each waypoint: the U is slow, the outside fast
corner_speed:: .db 4, 3, 2, 2, 3, 4, 5, 5

;; Distance below which the arc begins, by speed: what the arc advances along the
;; straight, plus the mean delay, half the movement of a frame
turn_dist:: .db 22, 22, 22, 22, 23, 24, 24, 23, 25

hud_places: .asciz "1    2    3    4"
hud_finish: .asciz "   FINISH    "
hud_press:  .asciz "PRESS ANY KEY"
team_bytes: .db TEAM_0, TEAM_1, TEAM_2, TEAM_3

track_rects::
    TRACK_RECT 2, 2, 11, 196     ;; left straight
    TRACK_RECT 2, 2, 33, 44      ;; top left
    TRACK_RECT 24, 2, 11, 120    ;; U, way down
    TRACK_RECT 24, 78, 32, 44    ;; U, bottom
    TRACK_RECT 45, 2, 11, 120    ;; U, way up
    TRACK_RECT 45, 2, 33, 44     ;; top right
    TRACK_RECT 67, 2, 11, 196    ;; right straight
    TRACK_RECT 2, 154, 38, 44    ;; bottom straight, in two halves
    TRACK_RECT 40, 154, 38, 44  
    .db TRACK_END

track_corners::
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 35, 2, NE
    CORNER_OUTER 24, 122, SW
    CORNER_OUTER 56, 122, SE
    CORNER_OUTER 45, 2, NW
    CORNER_OUTER 78, 2, NE
    CORNER_OUTER 78, 198, SE
    CORNER_OUTER 2, 198, SW
    CORNER_INNER 13, 46, NW
    CORNER_INNER 24, 46, NE
    CORNER_INNER 35, 78, SW
    CORNER_INNER 45, 78, SE
    CORNER_INNER 56, 46, NW
    CORNER_INNER 67, 46, NE
    CORNER_INNER 67, 154, SE
    CORNER_INNER 13, 154, SW
    .db TRACK_END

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

    call track_draw
    ld h, #LINE_Y
    ld b, #LINE_H
    call line_draw
    call fwk_text_init
    ld hl, #cars                 ;; nothing to wipe: the first race has no cars behind
    ld de, #cars + 1
    ld bc, #(CAR_COUNT * CAR_SIZE - 1)
    ld (hl), #0
    ldir
    call hud_init
    call race_reset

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


;; The race starts with a key pressed after all were released: the one of RUN, or one
;; held from before, does not count. Modified: AF,BC,HL
start_key:
    call cpct_isAnyKeyPressed_asm    ;; NZ when there is one
    or a
    ld hl, #waiting
    jr z, _sk_released
    ld a, (hl)
    cp #WAIT_PRESS
    ret nz
    ld (hl), #0
    ret
_sk_released:
    ld (hl), #WAIT_PRESS
    ret

;; Count the car of IX when it crosses the line: its position before this frame, the
;; one drawn, was on the other side. Modified: AF,HL
car_line:
    ld a, CAR_WP(ix)
    cp #LINE_WP
    ret nz
    ld a, #LINE_X
    cp CAR_X(ix)
    ret c                        ;; not there yet
    cp CAR_PREV_X(ix)
    ret nc                       ;; already past it
    jr lap_start

;; Put the cars back on the grid and wait for a key. Modified: AF,BC,DE,HL
race_reset:
    ld hl, #grid
    ld de, #cars
    ld bc, #(CAR_COUNT * CAR_SIZE)
    ldir
    xor a
    ld (finished), a
    ld (result_time), a
    ld a, #WAIT_RELEASE
    ld (waiting), a
    xor a
    ld hl, #order                ;; the grid is in order of position
    ld b, #CAR_COUNT
_rr_order:
    ld (hl), a
    inc a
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
    jr race_reset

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
    jr fuel_plan
_ls_flag:
    ld hl, #finished
    inc (hl)
    ld a, (hl)
    ld CAR_PLACE(ix), a
    ret

;; Once a lap: lift earlier if the fuel does not last the race at the pace of the last
;; lap, and later if there is some to spare. Modified: AF,BC,DE,HL
fuel_plan:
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
    dec a                        ;; the slipstream gives its extra speed for free
_bu_rate:
    ld hl, #burn_rate
    call table_get
    add a, b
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
    ld a, CAR_PLACE(ix)
    or a
    ld b, a
    ld a, CAR_PLACE(iy)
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
    push hl                      ;; on the same straight: clearly further along it
    call rank_distance
    add a, #RANK_MARGIN
    ld c, a
    jr c, _ru_behind
    push ix
    push iy
    pop ix
    call rank_distance
    pop ix
    cp c
    jr c, _ru_behind
    jr z, _ru_behind
    pop hl
_ru_swap:
    ld a, (hl)
    inc hl
    ld c, (hl)
    ld (hl), a
    dec hl
    ld (hl), c
    ret
_ru_behind:
    pop hl
    ret

;; Out: A = section of the lap of the car of IX: 0 from the line to the corner after it,
;; 1 to 7 the other straights, 8 from the last corner to the line. Modified: F
car_section:
    ld a, CAR_WP(ix)
    inc a
    cp #LINE_WP + 1
    ret nz
    ld a, #LINE_X
    cp CAR_X(ix)
    ld a, #LINE_WP + 1
    ret c                        ;; before the line
    xor a
    ret

;; Out: A = distance of the car of IX to its corner as if it were on the right lane, plus
;; RANK_BIAS, saturated. The lanes do not end at the same point: without this a car
;; on the outside would seem behind. Modified: F,DE,HL
rank_distance:
    ld a, CAR_WP(ix)
    cp #LINE_WP
    jr z, _rd_line
    ld hl, #lane_length
    call table_get
    ld e, a                      ;; E = signed length of one lane step
    ld a, CAR_DIST(ix)
    add a, #RANK_BIAS
    jr nc, _rd_lanes
    ld a, #DIST_MAX
_rd_lanes:
    ld l, a
    ld a, CAR_LANE(ix)
_rd_lane:
    or a
    jr z, _rd_done
    sub #LANE_STEP
    ld h, a
    ld a, l
    sub e
    ld l, a
    ld a, h
    jr _rd_lane
_rd_done:
    ld a, l
    ret
;; On the straight of the line the distance may be saturated: measure x, in lines, from
;; the line or from the left edge (car_section tells the two parts apart)
_rd_line:
    ld a, CAR_X(ix)
    sub #(LINE_X + 1)
    jr nc, _rd_scale
    add a, #(LINE_X + 1)
_rd_scale:
    add a, a
    add a, a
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
    ld bc, #(HUD_DIGIT_H * 256 + HUD_DIGIT_W)
    call cpct_drawSolidBox_asm
    pop hl
    pop ix
    push hl
    call hud_lap
    pop hl
    jp fwk_text_draw_small_digit

;; Fuel of the car in a place: a bar of HUD_BAR_W bytes, red when only one is left
hud_bar:
    sub #(CAR_COUNT + 1)
    ld (hud_cell), a
    ld hl, #order
    call table_get
    call car_ix
    ld a, CAR_FUEL(ix)           ;; level, rounded up
    add a, #0xFF                 ;; carry when the low byte is not 0
    ld a, CAR_FUEL+1(ix)
    adc a, #0
    ld c, #0
_hb_level:
    or a
    jr z, _hb_got
    inc c
    sub #FUEL_BAR
    jr nc, _hb_level
_hb_got:
    ld a, c
    cp #HUD_BAR_W
    jr c, _hb_fits
    ld a, #HUD_BAR_W
_hb_fits:
    ld c, a
    call hud_changed
    ret z
    push bc
    ld hl, #HUD_BAR_Y
    ld a, #HUD_SWATCH
    call hud_ptr
    ex de, hl                    ;; DE = screen address
    pop bc                       ;; C = level
    ld a, c
    or a
    jr z, _hb_empty
    push bc
    push de
    cp #2
    ld a, #FUEL_BYTE
    jr nc, _hb_colour
    ld a, #FUEL_LOW_BYTE
_hb_colour:
    ld b, #HUD_BAR_H
    call cpct_drawSolidBox_asm
    pop de
    pop bc
_hb_empty:
    ld a, #HUD_BAR_W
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
    ld a, #HUD_PRESS
    jr nz, _ht_lap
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
    add a, #0x30                 ;; "0"
    ld (hud_lap_digit), a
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
    cp #10
    ret c
    ld a, #9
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

;; Paint every asphalt rectangle, then round their corners. Modified: AF,BC,DE,HL
track_draw:
    ld hl, #track_rects
_td_rect:
    ld a, (hl)
    or a
    jr z, _td_corners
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
    push hl
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    pop hl
    jr _td_rect
_td_corners:
    ld hl, #track_corners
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
    add a, a                     ;; * 36, the bytes of a sprite (CAR_W * CAR_H)
    add a, a
    ld l, a
    ld h, #0
    ld c, l
    ld b, h                      ;; BC = direction * 4
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, bc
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
    ld a, #LINE_X
    sub l
    ret c
    cp c
    ret nc                       ;; the box does not reach the column of the line
    ld a, h
    cp #LINE_Y
    ret c                        ;; the U is above it
;; Chequered line, 1 byte wide. In: H = y, B = height. Modified: AF,BC,DE,HL
line_draw:
    ld l, #LINE_X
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
    call stop_speed
    or a
    jr nz, _cd_drive
    ld CAR_SPEED(ix), a          ;; parked
    ld CAR_DIR(ix), #DIR_WEST
    ret
_cd_drive:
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
    ld hl, #turn_dist
    call table_get
    ld b, a
    ld a, c
    cp b
    jr nc, _cd_speed
    ld a, CAR_WP(ix)
    inc a
    cp #WP_COUNT
    jr c, _cd_store_wp
    call new_form
    xor a
_cd_store_wp:
    ld CAR_WP(ix), a
    ld CAR_FROM(ix), #0
    ld CAR_TURN(ix), #TURN_STEPS
    jp car_drive                 ;; turn in this frame, so as not to run wide

_cd_speed:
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
    ld hl, #corner_speed
    call table_get
    cp #COAST_FLOOR
    jr c, _cd_floor
    ld a, #COAST_FLOOR
_cd_floor:
    cp CAR_SPEED(ix)
    jr nc, _cd_limit
    ld a, #1
    ld (coasting), a
    ld a, (fwk_system_frame_count)
    and #COAST_MASK
    ld a, CAR_SPEED(ix)
    jr nz, _cd_limit
    dec a
    jr _cd_limit
_cd_turning:
    dec a                        ;; in the arc only the corner it is in counts
    and #(WP_COUNT - 1)
_cd_corner:
    ld hl, #corner_speed
    call table_get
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
    ld a, CAR_TURN(ix)           ;; no acceleration in the arc
    or a
    jr nz, _cd_cruise
    ld a, (fwk_system_frame_count)
    and CAR_EXIT(ix)
    jr nz, _cd_cruise
    inc CAR_SPEED(ix)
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
    dec CAR_SPEED(ix)
_cd_pass:
    call overtake

    ;; In the arc of a corner: one heading every TURN_HOLD steps, towards the straight
    ld a, CAR_TURN(ix)
    or a
    jr z, _cd_wanted
    ld c, #0
_cd_arc:
    inc c                        ;; C = headings the straight is still away from
    sub #TURN_HOLD
    jr z, _cd_arc_end
    jr nc, _cd_arc
_cd_arc_end:
    ld a, CAR_TURN(ix)
    sub CAR_SPEED(ix)
    jr nc, _cd_arc_left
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
    ld a, (follows)
    or a
    jr z, _ov_return
    ld a, (pace)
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
    inc CAR_SLIP(ix)
    dec CAR_SLIP(ix)
    jr z, _ts_min
    dec CAR_SLIP(ix)
    inc a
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
    ld a, (rand)
    ld b, #RAND_STEPS
_nf_step:
    add a, a
    jr nc, _nf_next
    xor #RAND_TAPS
_nf_next:
    djnz _nf_step
    ld (rand), a
    ld CAR_FORM(ix), #0
    and #3
    ret z
    dec a
    jr z, _nf_slow
    dec a
    ret nz
    inc CAR_FORM(ix)
    ret
_nf_slow:
    dec CAR_FORM(ix)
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
    ld a, CAR_SPEED(iy)          ;; a parked car is out of the way: the next ones stop
    or a                         ;; behind it
    jr z, _tr_skip
    ;; Ahead when it drives to the next waypoint, or to the same one from nearer.
    ;; The car itself is neither.
    ld a, CAR_WP(ix)
    cp CAR_WP(iy)
    jr z, _tr_same
    inc a
    cp #WP_COUNT
    jr c, _tr_next
    xor a
_tr_next:
    cp CAR_WP(iy)
    jr nz, _tr_skip
    jr _tr_ahead
_tr_same:
    ld a, CAR_DIST(iy)
    cp CAR_DIST(ix)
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
    dec a                        ;; too near to turn behind it: open the gap
    cp #MIN_SPEED
    jr nc, _tr_limit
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
    djnz _tr_car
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
    ld a, e                      ;; STOP_STEP = 5
    add a, a
    add a, a
    add a, e
    add a, #STOP_X
    ld e, a
    ld a, CAR_X(ix)
    sub e
    jr c, _ss_there
    ret z
    add a, a                     ;; 2 steps more for each byte
    ret
_ss_there:
    xor a
    ret

;; Move the car of IX CAR_SPEED steps along CAR_DIR. Modified: AF,BC,DE,HL
car_move:
    ld a, CAR_SPEED(ix)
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
    ld a, CAR_SPEED(ix)
_ad_step:
    add hl, bc
    dec a
    jr nz, _ad_step
    ret
