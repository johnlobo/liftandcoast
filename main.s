.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _DATA

;; Starting grid. Cars of one lane must start FOLLOW_DIST or more apart: closer than
;; 24 lines they would overlap in the corners, and nothing slows a car below MIN_SPEED.
cars::
    CAR 67, 100, 8, 4, 6, 0, 0, 1
    CAR 67, 56, 8, 4, 6, 1, 8, 0
    CAR 55, 32, 4, 4, 5, 2, 8, 0
    CAR 53, 70, 0, 4, 4, 3, 0, 1

main_dir: .db 0                  ;; direction of the straight being driven
along:    .db 0                  ;; |target - position| along it, and 1 in
along_s:  .db 0                  ;; along_s when the target is the smaller one
cross:    .db 0                  ;; the same across it
cross_s:  .db 0
try_lane: .db 0                  ;; lane being considered for overtaking
follows:  .db 0                  ;; 1 when some car ahead sets the pace
gap_min:  .db 0                  ;; gap below which the car follows
limit:    .db 0                  ;; top speed for this frame: corner, car very close
clear:    .db 0                  ;; gap another lane needs to be clear
rand:     .db RAND_SEED
pace:     .db 0                  ;; cruising speed for this frame

.area _CODE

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

;; Top speed through the corner of each waypoint: the U is slow, the outside fast
corner_speed:: .db 4, 3, 2, 2, 3, 4, 5, 5

;; Distance below which the arc begins, by speed: what the arc advances along the
;; straight, plus the mean delay, half the movement of a frame
turn_dist:: .db 22, 22, 22, 22, 23, 24, 24, 23, 25

track_rects::
    TRACK_RECT 1, 2, 13, 196     ;; left straight
    TRACK_RECT 1, 2, 35, 44      ;; top left
    TRACK_RECT 23, 2, 13, 120    ;; U, way down
    TRACK_RECT 23, 78, 34, 44    ;; U, bottom
    TRACK_RECT 44, 2, 13, 120    ;; U, way up
    TRACK_RECT 44, 2, 35, 44     ;; top right
    TRACK_RECT 66, 2, 13, 196    ;; right straight
    TRACK_RECT 1, 154, 39, 44    ;; bottom straight, in two halves
    TRACK_RECT 40, 154, 39, 44
    .db TRACK_END

track_corners::
    CORNER_OUTER 1, 2, NW
    CORNER_OUTER 36, 2, NE
    CORNER_OUTER 23, 122, SW
    CORNER_OUTER 57, 122, SE
    CORNER_OUTER 44, 2, NW
    CORNER_OUTER 79, 2, NE
    CORNER_OUTER 79, 198, SE
    CORNER_OUTER 1, 198, SW
    CORNER_INNER 14, 46, NW
    CORNER_INNER 23, 46, NE
    CORNER_INNER 36, 78, SW
    CORNER_INNER 44, 78, SE
    CORNER_INNER 57, 46, NW
    CORNER_INNER 66, 46, NE
    CORNER_INNER 66, 154, SE
    CORNER_INNER 14, 154, SW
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

loop:
    call fwk_system_wait_frame
    ld hl, #car_draw             ;; first, ahead of the beam
    call cars_each
    ld hl, #car_drive
    call cars_each
    ld hl, #car_move
    call cars_each
    jr loop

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

;; Asphalt box. In: L = x, H = y, B = height, C = width. Modified: AF,BC,DE,HL
wipe:
    push bc
    call car_ptr
    pop bc
    ld a, #ASPHALT_BYTE
    jp cpct_drawSolidBox_asm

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
    call new_form                ;; a lap starts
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
    ld a, CAR_WP(ix)
    jr nz, _cd_turning
    ld a, #LIFT_DIST
    add a, CAR_LIFT(ix)
    ld b, a
    ld a, c
    cp b
    ld a, #DIST_MAX
    jr nc, _cd_limit             ;; the corner ahead is still far
    ld a, CAR_WP(ix)
    jr _cd_corner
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
    cp CAR_SPEED(ix)
    jr z, _cd_pass
    jr c, _cd_lift
    ld a, CAR_TURN(ix)           ;; no acceleration in the arc
    or a
    jr nz, _cd_pass
    ld a, (fwk_system_frame_count)
    and CAR_EXIT(ix)
    jr nz, _cd_pass
    inc CAR_SPEED(ix)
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
;; Out: carry set when it is not. Modified: AF,BC,DE,HL,IY
lane_try:
    ld (try_lane), a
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
;; Modified: F
top_speed:
    ld a, CAR_MAX(ix)
    add a, CAR_FORM(ix)
    inc CAR_SLIP(ix)
    dec CAR_SLIP(ix)
    jr z, _ts_min
    dec CAR_SLIP(ix)
    inc a
_ts_min:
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
    ld a, (limit)
    cp CAR_SPEED(iy)
    jr c, _tr_skip
    ld a, CAR_SPEED(iy)
    ld (limit), a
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

;; Move the car of IX CAR_SPEED steps along CAR_DIR; CAR_SPEED must not be 0
;; (MIN_SPEED >= 1). Modified: AF,BC,DE,HL
car_move:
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
