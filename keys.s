;; Keys: menu before the race (circuit, tyres, aero) and the orders of the player in it.
.module game_keys
.include "common.inc"

.area _CODE

;; The race starts with a key pressed after all were released: the one of RUN, or one
;; held from before, does not count. Left and right choose the circuit
;; instead, up and down the tyres of the player and A its aerodynamics.
;; Modified: AF,BC,DE,HL,IX,IY
start_key::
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
    call result_start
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
push_key::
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
push_set::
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
key_either::
    push de
    call cpct_isKeyPressed_asm
    pop hl
    ret nz
    jp cpct_isKeyPressed_asm
