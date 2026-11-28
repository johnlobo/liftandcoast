;; Pit lane: entry, state machine of the stop, garages, merging back.
.module game_pit
.include "common.inc"

.area _CODE

;; Out: carry set when the car of IY is in the pit, out of the way of the rest.
;; Modified: AF
in_pit::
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
pit_enter::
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
    ld CAR_SLIP(ix), #0          ;; it does not count down in the pit: it must not wait there
    ret

;; Drive the car of IX through the pit by its state. Modified: AF,BC,DE,HL,IY
pit_drive::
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
    call nc, car_flag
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
    ld a, CAR_NEXT(ix)           ;; and order other ones, should it stop again
    call tyre_order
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

;; The rivals ask for the pit on the lap they planned, or before it when their tyres have
;; lost TYRE_WORN; nobody does in practice. Modified: AF
pit_plan::
    ld a, CAR_AUTO(ix)
    or a
    ret z
    ld a, (race_laps)
    cp #PRACTICE
    ret z
    ld a, CAR_STOPS(ix)
    or a
    ret nz
    ld a, CAR_WEAR+1(ix)
    cp #TYRE_WORN
    jr nc, _pn_box
    ld a, CAR_LAP(ix)
    cp CAR_PIT_LAP(ix)
    ret c
_pn_box:
    ld CAR_BOX(ix), #1
    ret
