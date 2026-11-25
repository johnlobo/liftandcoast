;; Race flow: grid, reset, laps, finish, order of the cars.
.module game_race
.include "common.inc"

.area _CODE

;; Count the car of IX when it crosses the line: its position before this frame, the
;; one drawn, was on the other side. Modified: AF,HL
car_line::
    call line_straight
    ret nz
    ld a, (line_x)
    cp CAR_X(ix)
    ret c                        ;; not there yet
    cp CAR_PREV_X(ix)
    ret nc                       ;; already past it
    jp lap_start

;; Put the cars back on the grid and wait for a key. Modified: AF,BC,DE,HL
race_reset::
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
race_end::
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
    jr z, car_flag
    ld a, (finished)
    or a
    jr nz, car_flag
    inc CAR_LAP(ix)
    ld a, CAR_LAP(ix)
    dec a
    ret z                        ;; the first lap begins: nothing used yet
    call pit_plan
    jp fuel_plan
car_flag::
    ld hl, #finished
    inc (hl)
    ld a, (hl)
    ld CAR_PLACE(ix), a
    ret

;; Compare one pair of neighbours of the order in each frame and swap them when the one
;; behind is ahead. Modified: AF,BC,DE,HL,IX,IY
rank_update::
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
line_straight::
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
car_ix::
    ld ix, #cars
    or a
    ret z
    ld b, a
    ld de, #CAR_SIZE
_ci_next:
    add ix, de
    djnz _ci_next
    ret
