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
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible

    call panel_draw
    call hud_init
    call circuit_load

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



;; Copy the tables of circuit_number, draw it and put the cars on its grid.
;; Modified: AF,BC,DE,HL,IX,IY
circuit_load::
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
