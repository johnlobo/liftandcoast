;; Traffic: distance along the straight, overtaking, lane changes, slipstream and pace of the cars ahead.
.module game_traffic
.include "common.inc"

.area _CODE

;; Note how far along its straight the car of IX is, the same for every lane: lines on the
;; vertical ones and 3 a byte on the others, so as to fit in a byte; less is further.
;; Modified: AF,B
car_along::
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
overtake::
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

;; Lower pace, and limit when very close, to those of the cars ahead of IX.
;; Modified: AF,BC,DE,HL,IY
traffic::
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
