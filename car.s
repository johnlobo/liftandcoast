;; Car driving: steering along the lane, lift and coast, top speed, movement.
.module game_car
.include "common.inc"

.area _CODE

;; Steer the car of IX along its lane and set its speed (lift and coast).
;; Modified: AF,BC,DE,HL,IY
car_drive::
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
    ld a, (race_clock)           ;; frames of the race, not of the screen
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

;; Out: A = CAR_TOP of the car of IX, updated: form, push, aerodynamics, half the grip of
;; its tyres (not in practice) and slipstream. Counts the slipstream down.
;; Modified: F,B
top_speed:
    ld a, CAR_MAX(ix)
    add a, CAR_FORM(ix)
    add a, CAR_PUSH(ix)
    add a, CAR_DRAG(ix)
    ld b, a
    ld a, (race_laps)
    cp #PRACTICE                 ;; the tyres do not count in practice
    ld a, b
    jr z, _ts_slip
    ld b, CAR_GRIP(ix)           ;; half the grip of its tyres, signed
    sra b
    add a, b
_ts_slip:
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
    jr nc, _ts_max
    ld a, #MIN_SPEED
_ts_max:
    cp #(TOP_MAX + 1)
    jr c, _ts_store
    ld a, #TOP_MAX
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
rand_next::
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

;; In: HL = table, A = index. Out: A = entry. Modified: F,DE,HL
table_get::
    ld e, a
    ld d, #0
    add hl, de
    ld a, (hl)
    ret

;; In: A = target, E = position. Out: A = |target - position|,
;; C = 1 when the target is the smaller one. Unsigned, so any distance is valid.
axis_distance::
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
car_move::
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
