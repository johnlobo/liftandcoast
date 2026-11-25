;; Result of a race: what is noted about each car while it runs, and the screen that shows
;; it until a key is pressed.
.module game_result
.include "common.inc"

.area _DATA

race_clock:: .dw 0                ;; frames since the start
results:: .ds CAR_COUNT * RES_SIZE
res_by_place:: .ds CAR_COUNT      ;; numbers of the cars by their final place
res_place: .db 0                  ;; place being written, 0 the winner
res_y: .db 0                      ;; of its row
res_x: .db 0                      ;; of the next character
res_line: .db 0                   ;; line of the text being written
res_str: .dw 0
res_ground:: .db 0                 ;; solid byte behind the text being written
res_best: .dw 0                   ;; fastest lap of the race
res_time_won: .dw 0               ;; time and laps of the winner
res_laps_won: .db 0
res_text: .ds 12

.area _CODE

;; The race starts: forget the last one and note the tyres of each car.
;; Modified: AF,BC,DE,HL,IX,IY
result_start::
    ld hl, #0
    ld (race_clock), hl
    ld ix, #cars
    ld b, #CAR_COUNT
_rs_car:
    call result_ptr
    push iy
    pop hl
    ld c, #RES_SIZE
_rs_zero:
    ld (hl), #0
    inc hl
    dec c
    jr nz, _rs_zero
    ld RES_BEST(iy), #0xFF
    ld RES_BEST+1(iy), #0xFF
    ld a, CAR_TYRE(ix)
    ld RES_TYRE(iy), a
    ld de, #CAR_SIZE
    add ix, de
    djnz _rs_car
    ret

;; Out: IY = record of the car of IX (its number is CAR_AUTO). Modified: F
result_ptr:
    push af
    push de
    ld a, CAR_AUTO(ix)
    add a, a                     ;; * RES_SIZE
    ld e, a
    add a, a
    add a, a
    add a, e
    ld e, a
    ld d, #0
    ld iy, #results
    add iy, de
    pop de
    pop af
    ret

;; Once a frame for the car of IX: its time in the pit and the lap it went in.
;; Modified: AF,HL,IY
result_tick::
    ld a, CAR_PLACE(ix)
    or a
    ret nz
    ld a, CAR_PIT(ix)
    or a
    ret z
    call result_ptr
    inc RES_PITTIME(iy)
    jr nz, _rt_lap
    inc RES_PITTIME+1(iy)
_rt_lap:
    ld a, RES_STOPLAP(iy)
    or a
    ret nz
    ld a, CAR_LAP(ix)
    ld RES_STOPLAP(iy), a
    ret

;; The car of IX crosses the line, CAR_LAP still that of the lap it ends.
;; Modified: AF,HL
result_lap::
    push de
    push iy
    call result_ptr
    ld a, CAR_LAP(ix)
    or a
    jr z, _rl_begin              ;; from the grid: not a lap
    ld hl, (race_clock)
    ld e, RES_BEGAN(iy)
    ld d, RES_BEGAN+1(iy)
    or a
    sbc hl, de                   ;; HL = time of the lap
    ld e, RES_BEST(iy)
    ld d, RES_BEST+1(iy)
    push hl
    or a
    sbc hl, de
    pop hl
    jr nc, _rl_begin
    ld RES_BEST(iy), l
    ld RES_BEST+1(iy), h
_rl_begin:
    ld hl, (race_clock)
    ld RES_BEGAN(iy), l
    ld RES_BEGAN+1(iy), h
    pop iy
    pop de
    ret

;; The car of IX sees the flag. Modified: AF,HL
result_flag::
    push de
    push iy
    call result_ptr
    ld hl, (race_clock)
    ld RES_TIME(iy), l
    ld RES_TIME+1(iy), h
    pop iy
    pop de
    ret

;; Out of the result and back to the grid with a key, once all were released.
;; Modified: AF,BC,DE,HL,IX,IY
result_key::
    call cpct_isAnyKeyPressed_asm
    or a
    ld hl, #waiting
    jr z, _rk_released
    ld a, (hl)
    cp #WAIT_RESULT
    ret nz
    jp strategy_show
_rk_released:
    ld a, (hl)
    cp #WAIT_RESULT_RELEASE
    ret nz
    ld (hl), #WAIT_RESULT
    ret

;; Draw the result of the race. Modified: AF,BC,DE,HL,IX,IY
result_show::
    ld a, #WAIT_RESULT_RELEASE
    ld (waiting), a
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible
    call result_sort
    xor a
    ld (res_ground), a
    ld hl, #res_texts
    call result_texts
    ld hl, (circuit_name)
    ld bc, #(14 * 256 + RES_CIRCUIT_Y)
    call res_print
    ld a, (circuit_laps)
    ld hl, #res_text
    call two_digits
    xor a
    ld (res_text + 2), a
    ld hl, #res_text
    ld bc, #(42 * 256 + RES_CIRCUIT_Y)
    call res_print
    ld bc, #(1 * 256 + RES_RULE_Y)
    call res_rule
    ld bc, #(1 * 256 + RES_END_Y)
    call res_rule
    xor a
_rw_row:
    ld (res_place), a
    call result_row
    ld a, (res_place)
    inc a
    cp #CAR_COUNT
    jr c, _rw_row
    xor a
    ld (res_ground), a
    jp result_player

;; res_by_place from the final places, and the winner and the fastest lap.
;; Modified: AF,BC,DE,HL,IX,IY
result_sort:
    ld hl, #0xFFFF
    ld (res_best), hl
    ld c, #0                     ;; C = number of the car
_so_car:
    ld a, c
    call car_ix
    call final_place
    ld e, a                      ;; E = its place, penalties included
    ld d, #0                     ;; D = cars before it
    push bc
    xor a
_so_other:
    push af
    push de
    call car_ix
    pop de
    call final_place
    cp e
    jr nc, _so_next
    inc d
_so_next:
    pop af
    inc a
    cp #CAR_COUNT
    jr c, _so_other
    pop bc
    ld e, d
    ld d, #0
    ld hl, #res_by_place
    add hl, de
    ld (hl), c
    ld a, c
    call car_ix
    call result_ptr
    ld l, RES_BEST(iy)
    ld h, RES_BEST+1(iy)
    ld de, (res_best)
    push hl
    or a
    sbc hl, de
    pop hl
    jr nc, _so_slower
    ld (res_best), hl
_so_slower:
    inc c
    ld a, c
    cp #CAR_COUNT
    jr c, _so_car
    ld hl, (res_best)            ;; down to the tenth shown: all that print it are marked
    push hl
    ld bc, #5
    ld de, #res_text
    call res_digit               ;; HL = what is left over
    ex de, hl
    pop hl
    or a
    sbc hl, de
    ld (res_best), hl
    ld a, (res_by_place)
    call car_ix
    call result_ptr
    ld l, RES_TIME(iy)
    ld h, RES_TIME+1(iy)
    ld (res_time_won), hl
    ld a, CAR_LAP(ix)
    ld (res_laps_won), a
    ret

;; The row of res_place. Modified: AF,BC,DE,HL,IX,IY
result_row:
    ld a, (res_place)
    add a, a                     ;; * RES_ROW_H
    add a, a
    add a, a
    add a, a
    add a, #RES_ROWS_Y
    ld (res_y), a
    ld a, (res_place)
    ld e, a
    ld d, #0
    ld hl, #res_by_place
    add hl, de
    ld a, (hl)
    push af
    call car_ix
    xor a
    ld (res_ground), a
    pop af
    or a
    jr nz, _rr_texts
    ld a, #PANEL_LINE
    ld (res_ground), a
    ld a, (res_y)                ;; the player: on a dark band
    sub #3
    ld c, a
    ld b, #0
    ld de, #(RES_BAND_H * 256 + 40)
    ld a, #PANEL_LINE
    push bc
    call res_box
    pop bc
    ld b, #40
    ld de, #(RES_BAND_H * 256 + 40)
    ld a, #PANEL_LINE
    call res_box
_rr_texts:
    ld a, (res_place)
    add a, #0x31
    ld (res_text), a
    xor a
    ld (res_text + 1), a
    ld hl, #res_text
    ld b, #3
    call res_cell
    ld a, CAR_AUTO(ix)
    ld hl, #team_bytes
    call table_get
    push af
    ld a, (res_y)
    ld c, a
    ld b, #RES_SWATCH_X
    ld de, #(HUD_SWATCH_H * 256 + HUD_SWATCH_W)
    pop af
    call res_box
    ld a, CAR_AUTO(ix)
    ld hl, #res_names
    call res_pick
    ld b, #RES_NAME_X
    call res_cell
    call result_gap
    ld b, #RES_GAP_X
    call res_cell
    ;; Tyres: those it started with, and those of its stop
    call result_ptr
    ld hl, #tyre_letters
    ld a, RES_TYRE(iy)
    call table_get
    ld (res_text), a
    ld hl, #res_text + 1
    ld a, CAR_STOPS(ix)
    or a
    jr z, _rr_one
    ld (hl), #62                 ;; >
    inc hl
    push hl
    ld hl, #tyre_letters
    ld a, CAR_TYRE(ix)
    call table_get
    pop hl
    ld (hl), a
    inc hl
_rr_one:
    ld (hl), #0
    ld hl, #res_text
    ld b, #RES_TYRE_X
    call res_cell
    ;; Lap of the stop
    ld a, CAR_STOPS(ix)
    or a
    ld hl, #res_dash
    jr z, _rr_pit
    call result_ptr
    ld a, RES_STOPLAP(iy)
    ld hl, #res_text
    call two_digits
    xor a
    ld (res_text + 2), a
    ld hl, #res_text
_rr_pit:
    ld b, #RES_PIT_X
    call res_cell
    ;; Fastest lap, marked when it is that of the race
    call result_ptr
    ld l, RES_BEST(iy)
    ld h, RES_BEST+1(iy)
    ld a, h
    and l
    inc a
    ld hl, #res_dash
    jr z, _rr_best
    ld l, RES_BEST(iy)
    ld h, RES_BEST+1(iy)
    push hl
    ld de, #res_text
    call res_seconds             ;; DE = past its end
    pop hl
    ld bc, (res_best)
    or a
    sbc hl, bc
    ld a, h
    or a
    jr nz, _rr_end
    ld a, l
    cp #5
    jr nc, _rr_end
    ld a, #33                    ;; !
    ld (de), a
    inc de
_rr_end:
    xor a
    ld (de), a
    ld hl, #res_text
_rr_best:
    ld b, #RES_BEST_X
    jp res_cell

;; Out: HL = time of the winner, or what the car of IX lost: laps, seconds, or that it did
;; not stop. Modified: AF,BC,DE,HL,IY
result_gap:
    ld a, CAR_STOPS(ix)
    or a
    ld hl, #res_no_pit
    ret z
    call result_ptr
    ld a, (res_place)
    or a
    jr nz, _rg_behind
    ld l, RES_TIME(iy)
    ld h, RES_TIME+1(iy)
    ld de, #res_text             ;; M:SS.t
    ld bc, #3000                 ;; frames of a minute
    call res_digit
    ld a, #58                    ;; :
    ld (de), a
    inc de
    ld bc, #500
    call res_digit
    call res_units
    xor a
    ld (de), a
    ld hl, #res_text
    ret
_rg_behind:
    ld a, (res_laps_won)
    sub CAR_LAP(ix)
    jr z, _rg_seconds
    jr c, _rg_seconds
    cp #10                       ;; one digit
    jr c, _rg_laps
    ld a, #9
_rg_laps:
    add a, #0x30
    ld (res_text + 1), a
    ld a, #43                    ;; +
    ld (res_text), a
    ld hl, #res_lap
    ld de, #res_text + 2
    ld bc, #5
    ldir
    ld hl, #res_text
    ret
_rg_seconds:
    ld a, #43
    ld (res_text), a
    ld l, RES_TIME(iy)
    ld h, RES_TIME+1(iy)
    ld de, (res_time_won)
    or a
    sbc hl, de
    jr nc, _rg_later
    ld hl, #0
_rg_later:
    ld de, #res_text + 1
    call res_seconds
    xor a
    ld (de), a
    ld hl, #res_text
    ret

;; In: HL = frames, DE = text. Writes them as S.t or SS.t, 99.9 at most. Out: DE past it.
;; Modified: AF,BC,HL
res_seconds:
    push hl
    ld bc, #5000
    or a
    sbc hl, bc
    pop hl
    jr c, _se_fits
    ld hl, #4999
_se_fits:
    ld bc, #500
    call res_digit
    dec de
    ld a, (de)
    cp #0x30
    jr z, res_units              ;; no leading 0
    inc de
res_units:
    ld bc, #50
    call res_digit
    ld a, #46                    ;; .
    ld (de), a
    inc de
    ld bc, #5

;; In: HL = value, BC = unit, DE = text. Writes the digit of the units HL holds.
;; Out: HL = what is left, DE past the digit. Modified: AF
res_digit:
    ld a, #0x2F
_di_next:
    inc a
    or a
    sbc hl, bc
    jr nc, _di_next
    add hl, bc
    ld (de), a
    inc de
    ret

;; The lines about the player. Modified: AF,BC,DE,HL,IX,IY
result_player:
    ld ix, #cars
    ld hl, #res_by_place
    ld b, #0                     ;; B = its place, from 0
_pl_find:
    ld a, (hl)
    or a
    jr z, _pl_found
    inc hl
    inc b
    jr _pl_find
_pl_found:
    ld a, b
    add a, #0x31
    ld (res_text), a
    xor a
    ld (res_text + 1), a
    push bc
    ld hl, #res_text
    ld bc, #(RES_FINISH_X * 256 + RES_GRID_Y)
    call res_print
    pop bc
    ld a, #(CAR_COUNT - 1)       ;; it starts last
    sub b
    add a, #0x30
    ld (res_text), a
    ld hl, #res_text
    ld bc, #(RES_GAINED_X * 256 + RES_GRID_Y)
    call res_print
    ld hl, #tyre_letters + TYRES ;; those of the aerodynamics
    ld a, CAR_AERO(ix)
    call table_get
    ld (res_text), a
    ld hl, #res_text
    ld bc, #(RES_AERO_X * 256 + RES_FUEL_Y)
    call res_print
    ld bc, #(RES_BAR_X * 256 + RES_FUEL_Y + 2)
    ld de, #(HUD_BAR_H * 256 + HUD_BAR_W)
    ld a, #FUEL_EMPTY_BYTE
    call res_box
    call fuel_level
    ld a, c
    or a
    jr z, _pl_pit
    cp #HUD_BAR_W
    jr c, _pl_bar
    ld a, #HUD_BAR_W
_pl_bar:
    ld e, a
    ld d, #HUD_BAR_H
    ld bc, #(RES_BAR_X * 256 + RES_FUEL_Y + 2)
    ld a, #FUEL_BYTE
    call res_box
_pl_pit:
    ld a, CAR_STOPS(ix)
    or a
    ld hl, #res_dash
    jr z, _pl_time
    call result_ptr
    ld l, RES_PITTIME(iy)
    ld h, RES_PITTIME+1(iy)
    ld de, #res_text
    call res_seconds
    xor a
    ld (de), a
    ld hl, #res_text
_pl_time:
    ld bc, #(RES_PITTIME_X * 256 + RES_PIT_Y)
    jp res_print

;; In: A = index, HL = table of words. Out: HL = entry. Modified: F,DE
res_pick::
    add a, a
    ld e, a
    ld d, #0
    add hl, de
    ld e, (hl)
    inc hl
    ld d, (hl)
    ex de, hl
    ret

;; Texts of a table: x, y and string, up to PANEL_END. Modified: AF,BC,DE,HL,IX,IY
result_texts::
    ld a, (hl)
    cp #PANEL_END
    ret z
    ld b, a
    inc hl
    ld c, (hl)
    inc hl
    push hl
    call res_print
    pop hl
_tx_skip:
    ld a, (hl)
    inc hl
    or a
    jr nz, _tx_skip
    jr result_texts

;; In: HL = string, B = x, on the row being written. Modified: AF,BC,DE,HL,IY
res_cell:
    ld a, (res_y)
    ld c, a
    push ix
    call res_print
    pop ix
    ret

;; Write a string of the font, and '.' and '+', which it lacks, with boxes.
;; In: HL = string, B = x, C = y. Modified: AF,BC,DE,HL,IY
res_print::
    push ix
    ld (res_str), hl
    ld a, b
    ld (res_x), a
    ld a, c
    ld (res_line), a
_pr_next:
    ld hl, (res_str)
    ld a, (hl)
    or a
    jr z, _pr_done
    inc hl
    ld (res_str), hl
    cp #46
    jr z, _pr_point
    cp #43
    jr z, _pr_plus
    ld (hud_char), a
    ld a, (res_x)
    ld c, a
    ld a, (res_line)
    ld l, a
    ld h, #0
    call fwk_video_get_ptr
    ld iy, #hud_char
    call fwk_text_draw
    jr _pr_step
_pr_point:                       ;; one pixel wide
    ld de, #(2 * 256 + 1)
    ld bc, #(RIGHT_PIXEL * 256 + 6)
    call _pr_dot
    jr _pr_step
_pr_plus:                        ;; one pixel up and down, three across
    ld de, #(5 * 256 + 1)
    ld bc, #(RIGHT_PIXEL * 256 + 2)
    call _pr_dot
    ld de, #(1 * 256 + 1)
    ld bc, #(TEXT_BYTE * 256 + 4)
    call _pr_dot
    ld hl, #res_x
    inc (hl)
    ld de, #(1 * 256 + 1)
    ld bc, #(LEFT_PIXEL * 256 + 4)
    call _pr_dot
    ld hl, #res_x
    dec (hl)
_pr_step:
    ld hl, #res_x
    inc (hl)
    inc (hl)
    jr _pr_next
_pr_done:
    pop ix
    ret
_pr_dot:                         ;; B = solid byte, C = line inside the character, D, E = height, width
    ld a, (res_line)
    add a, c
    ld c, a
    ld a, b                      ;; the pixel it leaves keeps the background
    cpl
    push hl
    ld hl, #res_ground
    and (hl)
    pop hl
    or b
    push af
    ld a, (res_x)
    ld b, a
    pop af
    jp res_box

;; In: B = x, C = y of a rule across the table. Modified: AF,BC,DE,HL
res_rule::
    push bc
    ld de, #(1 * 256 + 39)
    ld a, #PANEL_LINE
    call res_box
    pop bc
    ld b, #40
    ld de, #(1 * 256 + 39)
    ld a, #PANEL_LINE

;; In: A = solid byte, B = x, C = y, D = height, E = width up to 64.
;; Modified: AF,BC,DE,HL
res_box::
    push de
    push af
    ld l, c
    ld h, #0
    ld c, b
    call fwk_video_get_ptr
    ex de, hl
    pop af
    pop bc
    jp cpct_drawSolidBox_asm

res_texts:
    PANEL_TEXT 29, 8, ^/"RACE RESULT"/
    PANEL_TEXT 48, RES_CIRCUIT_Y, ^/"LAPS"/
    PANEL_TEXT 2, RES_HEAD_Y, ^/"POS"/
    PANEL_TEXT RES_NAME_X, RES_HEAD_Y, ^/"CAR"/
    PANEL_TEXT RES_GAP_X, RES_HEAD_Y, ^/"TIME"/
    PANEL_TEXT RES_TYRE_X, RES_HEAD_Y, ^/"TYRE"/
    PANEL_TEXT RES_PIT_X, RES_HEAD_Y, ^/"PIT"/
    PANEL_TEXT RES_BEST_X, RES_HEAD_Y, ^/"BEST"/
    PANEL_TEXT 2, 136, ^/"YOUR RACE"/
    PANEL_TEXT 2, RES_GRID_Y, ^/"GRID 4"/
    PANEL_TEXT 20, RES_GRID_Y, ^/"FINISH"/
    PANEL_TEXT 44, RES_GRID_Y, ^/"GAINED"/
    PANEL_TEXT 2, RES_FUEL_Y, ^/"AERO"/
    PANEL_TEXT 20, RES_FUEL_Y, ^/"FUEL LEFT"/
    PANEL_TEXT 2, RES_PIT_Y, ^/"PIT TIME"/
    PANEL_TEXT 27, 188, ^/"PRESS ANY KEY"/
    .db PANEL_END
res_names:: .dw res_you, res_blue, res_cyan, res_yellow
res_you:    .asciz "YOU"
res_blue:   .asciz "BLUE"
res_cyan:   .asciz "CYAN"
res_yellow: .asciz "YELLOW"
res_no_pit: .asciz "NO PIT"
res_lap:    .asciz " LAP"
res_dash:   .asciz "-"
