.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _DATA

;; On the grid: a slow car leads, so the others catch it and follow.
cars::
    CAR 70, 120, 4, 3, 6, 0
    CAR 70, 60, 4, 4, 6, 1
    CAR 52, 14, 2, 4, 5, 2
    CAR 49, 60, 0, 4, 4, 3

ax:     .db 0                    ;; |target x - car x|, bytes
ay:     .db 0                    ;; |target y - car y|, lines
sign_x: .db 0                    ;; 1 when the target is to the left
sign_y: .db 0                    ;; 1 when the target is above
gap_min: .db 0                   ;; gap below which the car follows
limit:  .db 0                    ;; top speed for this frame: corner, car very close
pace:   .db 0                    ;; cruising speed for this frame

.area _CODE

;; One waypoint per corner, since the car lifts at every one: a lap with a U in the
;; middle, right and left turns. The car must stay on the asphalt driving between
;; these points.
wp_x:: .db 5, 26, 26, 49, 49, 70, 70, 5
wp_y:: .db 14, 14, 92, 92, 14, 14, 168, 168

track_rects::
    TRACK_RECT 2, 4, 11, 190     ;; left straight
    TRACK_RECT 2, 4, 32, 36      ;; top left
    TRACK_RECT 23, 4, 11, 114    ;; U, way down
    TRACK_RECT 23, 82, 34, 36    ;; U, bottom
    TRACK_RECT 46, 4, 11, 114    ;; U, way up
    TRACK_RECT 46, 4, 32, 36     ;; top right
    TRACK_RECT 67, 4, 11, 190    ;; right straight
    TRACK_RECT 2, 158, 38, 36    ;; bottom straight, in two halves
    TRACK_RECT 40, 158, 38, 36
    .db TRACK_END

;; 8.8 displacement of one speed step, per direction: N, NE, E, SE, S, SW, W, NW
vel_x:: .dw 0, VEL_X_DIAG, VEL_X, VEL_X_DIAG, 0, -VEL_X_DIAG, -VEL_X, -VEL_X_DIAG
vel_y:: .dw -VEL_Y, -VEL_Y_DIAG, 0, VEL_Y_DIAG, VEL_Y, VEL_Y_DIAG, 0, -VEL_Y_DIAG

;; Quadrant directions, indexed by sign_y * 2 + sign_x
diag_dir: .db 3, 5, 1, 7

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
    ld hl, #car_draw             ;; first, while the beam is in vertical blanking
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

;; Paint every asphalt rectangle. Modified: AF,BC,DE,HL
track_draw:
    ld hl, #track_rects
_td_rect:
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
    push hl
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    pop hl
    jr _td_rect

;; Draw the car of IX and wipe only the edges it uncovers, so it is never missing
;; from the screen. The sprites are opaque and cars never leave the asphalt nor
;; overlap. Modified: AF,BC,DE,HL
car_draw:
    ld l, CAR_X(ix)
    ld h, CAR_Y(ix)
    call car_ptr
    ld a, CAR_DIR(ix)
    ld CAR_DRAWN_DIR(ix), a
    ld l, a
    ld h, #0
    add hl, hl                   ;; * 64, the bytes of a sprite (CAR_W * CAR_H)
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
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

;; Steer the car of IX towards its waypoint and set its speed (lift and coast).
;; Modified: AF,BC,DE,HL,IY
car_drive:
    ld a, CAR_WP(ix)
    ld hl, #wp_x
    call table_get
    ld e, CAR_X(ix)
    call axis_distance
    ld (ax), a
    ld a, c
    ld (sign_x), a
    ld a, CAR_WP(ix)
    ld hl, #wp_y
    call table_get
    ld e, CAR_Y(ix)
    call axis_distance
    ld (ay), a
    ld a, c
    ld (sign_y), a

    ;; Distance in lines, 4*|dx| + |dy|, saturated at DIST_MAX
    ld a, (ax)
    add a, a
    jr c, _cd_far
    add a, a
    jr c, _cd_far
    ld b, a
    ld a, (ay)
    add a, b
    jr nc, _cd_dist
_cd_far:
    ld a, #DIST_MAX
_cd_dist:
    ld CAR_DIST(ix), a
    cp #TURN_DIST
    jr nc, _cd_speed
    ld a, CAR_WP(ix)
    inc a
    cp #WP_COUNT
    jr c, _cd_store_wp
    xor a
_cd_store_wp:
    ld CAR_WP(ix), a
    ld CAR_DIST(ix), #DIST_MAX
    ret                          ;; same course this frame, new target next one

_cd_speed:
    cp #LIFT_DIST
    ld a, #MIN_SPEED
    jr c, _cd_limit
    ld a, #DIST_MAX
_cd_limit:
    ld (limit), a
    ld a, CAR_MAX(ix)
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
    jr z, _cd_steer
    jr c, _cd_lift
    inc CAR_SPEED(ix)
    jr _cd_steer
_cd_lift:
    dec CAR_SPEED(ix)

_cd_steer:
    call wanted_dir
    sub CAR_DIR(ix)
    and #DIR_MASK                ;; eighths of a turn clockwise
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

;; Lower pace, and limit when very close, to those of the cars ahead of IX.
;; Modified: AF,BC,DE,HL,IY
traffic:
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
    ld a, CAR_X(iy)
    ld e, CAR_X(ix)
    call axis_distance
    add a, a
    jr c, _tr_skip
    add a, a                     ;; a byte is 4 lines wide
    jr c, _tr_skip
    ld b, a
    ld a, CAR_Y(iy)
    ld e, CAR_Y(ix)
    call axis_distance
    add a, b
    jr c, _tr_skip
    ld hl, #gap_min
    cp (hl)
    jr nc, _tr_skip
    ld CAR_FOLLOW(ix), #RELEASE_DIST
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

;; Out: A = direction (0..7) closest to the target. Modified: AF,BC,DE,HL
;; An axis wins alone when it is at least twice the other one, both in lines (a
;; byte is 4 lines wide): x when 4*ax >= 2*ay, y when ay >= 8*ax. Reduced to
;; 2*ax >= ay and ay/8 >= ax, exact in 8 bits for any distance.
wanted_dir:
    ld a, (ax)
    ld b, a
    ld a, (ay)
    ld c, a
    ld a, b
    add a, a
    jr c, _wd_x                  ;; 2*ax > 255 >= ay
    cp c
    jr c, _wd_not_x
_wd_x:
    ld a, (sign_x)               ;; E = 2, W = 6
    add a, a
    add a, a
    add a, #DIR_EAST
    ret
_wd_not_x:
    ld a, c
    srl a
    srl a
    srl a
    cp b
    jr c, _wd_diag
    ld a, (sign_y)               ;; S = 4, N = 0
    xor #1
    add a, a
    add a, a
    ret
_wd_diag:
    ld a, (sign_y)
    add a, a
    ld hl, #sign_x
    add a, (hl)
    ld hl, #diag_dir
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
