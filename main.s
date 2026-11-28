;; Entry point: init, main loop, one frame of the race, circuit loading.
.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _CODE

_main::
    call fwk_project_init
    call fwk_video_init
    ld hl, #game_palette
    ld de, #PALETTE_SIZE
    call cpct_setPalette_asm
    call strategy_show

loop:
    ld a, (no_wait)
    or a
    call z, fwk_system_wait_frame
    ld a, (waiting)
    cp #WAIT_RESULT
    jr c, _lp_race
    cp #WAIT_STRATEGY
    jr nc, _lp_menu
    call result_key
    jr loop
_lp_menu:
    call strategy_key
    jr loop
_lp_race:
    ld a, (slow_every)           ;; one frame in slow_every the race stands still
    or a
    jr z, _lp_go
    ld hl, #slow_left
    dec (hl)
    jr nz, _lp_go
    ld (hl), a
    jr loop
_lp_go:
    call trail_erase             ;; first, ahead of the beam
    ld hl, #car_draw
    call cars_each
    call trail_draw
    ld a, (waiting)
    or a
    jr z, race_frame
    call hud_update
    call start_key
    jr loop
race_frame:
    ld hl, (race_clock)
    inc hl
    ld (race_clock), hl
    ld hl, #result_tick
    call cars_each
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



;; The whole screen of the race, from nothing. Modified: AF,BC,DE,HL,IX,IY
screen_start::
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible
    ld hl, #hud_none             ;; no title half written
    ld (hud_next), hl
    call panel_draw
    call hud_init
    jp circuit_load

;; Copy the tables of circuit_number, draw it and put the cars on its grid.
;; Modified: AF,BC,DE,HL,IX,IY
circuit_load::
    call circuit_copy
    jr _cl_draw
;; Copy the tables of circuit_number. Modified: AF,BC,DE,HL
circuit_copy::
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
    ret
_cl_draw:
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
