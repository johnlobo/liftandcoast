;; Strategy: fuel plan and burn, tyres and wear, aerodynamics.
.module game_strategy
.include "common.inc"

.area _CODE

;; Once a lap: lift earlier if the fuel does not last the race at the pace of the last
;; lap, and later if there is some to spare. Modified: AF,BC,DE,HL
fuel_plan::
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
burn::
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

;; Set the aerodynamics A of the car of IX. Modified: AF,DE,HL
aero_set::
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
tyre_set::
    ld CAR_TYRE(ix), a
    ld hl, #tyre_grip
    call table_get
    ld CAR_GRIP(ix), a
    xor a
    ld CAR_WEAR(ix), a
    ld CAR_WEAR+1(ix), a
    ret

;; Order tyres A (0 to TYRES) for the next stop of the car of IX, or the ones after them
;; when it wears those now: a race takes two compounds. Modified: AF
tyre_order::
    cp #TYRES
    jr c, _to_known
    xor a
_to_known:
    cp CAR_TYRE(ix)
    jr z, _to_worn
    ld CAR_NEXT(ix), a
    ret
_to_worn:
    inc a
    jr tyre_order

;; Wear the tyres of the car of IX, in the arc of a corner: every 256 units cost one
;; sixteenth of a step of grip, never below GRIP_DEAD,
;; and the last one takes it there. Modified: AF,B,DE,HL
tyre_wear::
    ld a, (asphalt)              ;; its row of tyre_rate
    ld e, a
    add a, a
    add a, e                     ;; * TYRES
    add a, CAR_TYRE(ix)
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
    ld a, h
    cp #TYRE_LIFE                ;; worn out: the same poor grip on every compound
    ld a, #GRIP_DEAD
    jr nc, _tw_grip
    ld b, h
    ld a, CAR_TYRE(ix)
    ld hl, #tyre_grip
    call table_get
    sub b
    jp p, _tw_grip
    cp #GRIP_DEAD                ;; both negative: never worse than worn out
    jr nc, _tw_grip
    ld a, #GRIP_DEAD
_tw_grip:
    ld CAR_GRIP(ix), a
    ret

;; In: A = waypoint. Out: A = top speed of the car of IX through its corner, by its tyres;
;; they do not count in practice. Modified: F,DE,HL
corner_limit::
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
