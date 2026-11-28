;; Strategy screen before a race: circuit, tyres and aerodynamics of the player, and those
;; the rivals have drawn.
.module game_menu
.include "common.inc"

.area _DATA

rival_picks:: .ds CAR_COUNT * PICK_SIZE  ;; by number of the car; that of the player unused
menu_row:: .db 0                  ;; row of the cursor
menu_drawing: .db 0               ;; row being drawn
menu_y: .db 0                     ;; and its first line
menu_text: .ds 4

.area _CODE

;; Draw the lots of the rivals: tyres, lap of the stop, tyres of the stop and aerodynamics.
;; The screen shows only tyres and aerodynamics: the stop is theirs to keep secret.
;; Modified: AF,BC,DE,HL
rivals_draw:
    ld hl, #rival_picks + PICK_SIZE
    ld b, #(CAR_COUNT - 1)
_rv_car:
    call rival_three
    ld (hl), a
    ld c, a                      ;; C = tyres
    inc hl
    call rand_next               ;; lap of its stop: later on harder tyres
    and #3
    add a, c
    add a, #PIT_FIRST
    ld (hl), a
    inc hl
    call rival_three
    ld (hl), a
    inc hl
    call rival_three
    ld (hl), a
    inc hl
    djnz _rv_car
    ret

;; Out: A = 0, 1 or 2, the middle one twice as often. Modified: F
rival_three:
    call rand_next
    and #3
    cp #3
    ret c
    ld a, #1                     ;; TYRE_M, AERO_M
    ret

;; In: A = number of a car. Out: HL = its picks. Modified: AF,DE
rival_ptr::
    add a, a                     ;; * PICK_SIZE
    add a, a
    ld e, a
    ld d, #0
    ld hl, #rival_picks
    add hl, de
    ret

;; The strategy screen, from nothing, with new lots for the rivals.
;; Modified: AF,BC,DE,HL,IX,IY
strategy_show::
    ld a, #WAIT_STRATEGY_RELEASE
    ld (waiting), a
    call rivals_draw
    call fwk_text_init
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible
    call circuit_copy
    xor a
    ld (menu_row), a
    ld (res_ground), a
    ld hl, #menu_texts
    call result_texts
    ld bc, #(1 * 256 + MENU_RULE_Y)
    call res_rule
    call menu_rivals
    xor a
    call menu_draw_row
    ld a, #1
    call menu_draw_row
    ld a, #2
    jp menu_draw_row

;; Keys of the screen, one action per press. Modified: AF,BC,DE,HL,IX,IY
strategy_key::
    call cpct_isAnyKeyPressed_asm
    or a
    ld hl, #waiting
    jr z, _mk_released
    ld a, (hl)
    cp #WAIT_STRATEGY
    ret nz
    ld (hl), #WAIT_STRATEGY_RELEASE
    ld de, #KEY_SPACE
    ld hl, #JOY_FIRE1
    call key_either
    jp nz, screen_start          ;; to the grid
    ld de, #KEY_UP
    ld hl, #JOY_UP
    call key_either
    ld c, #(MENU_ROWS - 1)       ;; one back
    jr nz, _mk_move
    ld de, #KEY_DOWN
    ld hl, #JOY_DOWN
    call key_either
    ld c, #1
    jr nz, _mk_move
    ld de, #KEY_RIGHT
    ld hl, #JOY_RIGHT
    call key_either
    ld c, #1
    jr nz, _mk_change
    ld de, #KEY_LEFT
    ld hl, #JOY_LEFT
    call key_either
    ret z
    ld c, #0xFF                  ;; one less
    jr _mk_change
_mk_released:
    ld a, (hl)
    cp #WAIT_STRATEGY_RELEASE
    ret nz
    ld (hl), #WAIT_STRATEGY
    ret
_mk_move:
    ld a, (menu_row)
    ld b, a
    add a, c
    cp #MENU_ROWS
    jr c, _mk_moved
    sub #MENU_ROWS
_mk_moved:
    ld (menu_row), a
    push af
    ld a, b
    call menu_draw_row
    pop af
    jp menu_draw_row
_mk_change:                      ;; C = 1 or -1
    ld a, (menu_row)
    or a
    jr nz, _mk_choice
    ld a, (circuits_count)
    ld b, a
    ld hl, #circuit_number
    call menu_step
    call circuit_copy
    xor a
    jp menu_draw_row
_mk_choice:
    dec a
    ld hl, #tyre_choice
    jr z, _mk_step
    ld hl, #aero_choice
_mk_step:
    ld b, #3                     ;; TYRES, AEROS
    call menu_step
    ld a, (menu_row)
    jp menu_draw_row

;; Move the value at HL by C, 1 or -1, round B values. Modified: AF
menu_step:
    ld a, (hl)
    add a, c
    cp #0xFF
    jr nz, _ms_top
    ld a, b
    dec a
_ms_top:
    cp b
    jr c, _ms_store
    xor a
_ms_store:
    ld (hl), a
    ret

;; Draw the row A: cursor, name, value and bars. Modified: AF,BC,DE,HL,IY
menu_draw_row:
    ld (menu_drawing), a
    ld e, a                      ;; MENU_ROW_Y + row * MENU_ROW_H
    add a, a
    add a, e                     ;; * 3
    add a, a
    add a, a
    add a, a                     ;; * 24
    add a, e
    add a, e                     ;; * 26
    add a, #MENU_ROW_Y
    ld (menu_y), a
    ld hl, #menu_row
    ld a, (menu_drawing)
    cp (hl)
    ld a, #0
    jr nz, _md_ground
    ld a, #PANEL_LINE            ;; a dark band under the cursor
_md_ground:
    ld (res_ground), a
    ld a, (menu_y)
    sub #2
    ld c, a
    ld b, #0
    ld de, #(MENU_BAND_H * 256 + 40)
    ld a, (res_ground)
    push bc
    call res_box
    pop bc
    ld b, #40
    ld de, #(MENU_BAND_H * 256 + 40)
    ld a, (res_ground)
    call res_box
    ld a, (res_ground)
    or a
    jr z, _md_name
    ld hl, #menu_cursor
    ld b, #0
    call menu_at
_md_name:
    ld a, (menu_drawing)
    ld hl, #menu_names
    call res_pick
    ld b, #MENU_NAME_X
    call menu_at
    ld a, (menu_drawing)
    or a
    jr nz, _md_choice
    ld hl, (circuit_name)
    ld b, #MENU_VALUE_X
    call menu_at
    ld a, (circuit_number)       ;; its shape
    ld hl, #circuit_maps
    call res_pick
    call boxes_draw
    ld a, (circuit_laps)
    ld hl, #menu_text
    call two_digits
    xor a
    ld (menu_text + 2), a
    ld hl, #menu_text
    ld b, #MENU_LAPS_X
    call menu_under
    ld hl, #menu_laps
    ld b, #(MENU_LAPS_X + 6)
    call menu_under
    ld hl, #menu_wear            ;; how fast its asphalt wears the tyres
    ld b, #MENU_WEAR_X
    call menu_under
    ld a, (asphalt)
    inc a
    add a, a                     ;; 2, 4 or 6
    ld bc, #(MENU_WEAR_BAR_X * 256 + 6)
    jp menu_bar
_md_choice:
    dec a
    jr nz, _md_aero
    call menu_icon
    ld a, (tyre_choice)
    ld hl, #menu_tyres
    call res_pick
    ld b, #MENU_VALUE_X
    call menu_at
    ld hl, #menu_grip
    ld b, #MENU_VALUE_X
    call menu_under
    ld a, (tyre_choice)          ;; grip of new tyres
    ld hl, #tyre_bars
    call table_get
    ld bc, #(MENU_BAR1_X * 256 + 6)
    call menu_bar
    ld hl, #menu_life
    ld b, #MENU_LABEL2_X
    call menu_under
    ld a, (tyre_choice)          ;; life
    ld hl, #(tyre_bars + TYRES)
    call table_get
    ld bc, #(MENU_BAR2_X * 256 + 6)
    jr menu_bar
_md_aero:
    ld a, (aero_choice)
    ld hl, #menu_aeros
    call res_pick
    ld b, #MENU_VALUE_X
    call menu_at
    ld hl, #menu_speed
    ld b, #MENU_VALUE_X
    call menu_under
    call menu_aero_entry         ;; E = added to the speed, D = to the corners
    ld a, e
    add a, #SPEED_SCALE
    ld bc, #(MENU_BAR1_X * 256 + SPEED_SCALE * 2 - 1)
    call menu_bar
    ld hl, #menu_corner
    ld b, #MENU_LABEL2_X
    call menu_under
    call menu_aero_entry
    ld a, d
    add a, #CORNER_SCALE
    ld bc, #(MENU_BAR2_X * 256 + CORNER_SCALE * 2 - 1)
    jr menu_bar

;; The icon of the chosen tyres, on the ground of the row. Modified: AF,BC,DE,HL
menu_icon:
    ld a, (menu_y)
    dec a
    ld l, a
    ld h, #0
    ld c, #MENU_ICON_X
    call fwk_video_get_ptr
    push hl
    ld a, (res_ground)
    or a
    ld a, (tyre_choice)
    jr z, _mi_plain
    add a, #TYRES                ;; those on the band of the cursor
_mi_plain:
    ld hl, #tyre_icons
    call res_pick
    pop de
    ld bc, #(MENU_ICON_H * 256 + MENU_ICON_W)
    jp cpct_drawSprite_asm

;; Out: E, D = the entry of aero_table of the chosen one. Modified: AF,HL
menu_aero_entry:
    ld a, (aero_choice)
    add a, a
    ld e, a
    ld d, #0
    ld hl, #aero_table
    add hl, de
    ld e, (hl)
    inc hl
    ld d, (hl)
    ret

;; In: A = level, B = x, C = width: a bar on the second line of the row.
;; Modified: AF,BC,DE,HL
menu_bar:
    push af
    ld e, c
    ld d, #MENU_BAR_H
    ld a, (menu_y)
    add a, #(MENU_LINE2 + 1)
    ld c, a
    push bc
    ld a, #FUEL_EMPTY_BYTE
    call res_box
    pop bc
    pop af
    or a
    ret z
    ld e, a
    ld d, #MENU_BAR_H
    ld a, #FUEL_BYTE
    jp res_box

;; In: HL = string, B = x: on the first or on the second line of the row.
;; Modified: AF,BC,DE,HL,IY
menu_at:
    ld a, (menu_y)
    ld c, a
    jp res_print
menu_under:
    ld a, (menu_y)
    add a, #MENU_LINE2
    ld c, a
    jp res_print

;; Colour, name, tyres and aerodynamics of each rival. Modified: AF,BC,DE,HL,IY
menu_rivals:
    ld a, #1
_mv_car:
    ld (menu_drawing), a
    ld e, a                      ;; y = MENU_RIVAL_Y + (car - 1) * MENU_RIVAL_H
    add a, a
    add a, a
    add a, e                     ;; * 5
    add a, a                     ;; * 10
    add a, #(MENU_RIVAL_Y - 10)
    ld (menu_y), a
    ld a, (menu_drawing)
    ld hl, #team_bytes
    call table_get
    push af
    ld a, (menu_y)
    ld c, a
    ld b, #MENU_NAME_X
    ld de, #(HUD_SWATCH_H * 256 + HUD_SWATCH_W)
    pop af
    call res_box
    ld a, (menu_drawing)
    ld hl, #res_names
    call res_pick
    ld b, #(MENU_NAME_X + 4)
    call menu_at
    ld a, (menu_drawing)
    call rival_ptr
    ld a, (hl)                   ;; PICK_TYRE
    ld hl, #tyre_letters
    call table_get
    ld b, #MENU_RTYRE_X
    call menu_letter
    ld a, (menu_drawing)
    call rival_ptr
    ld de, #PICK_AERO
    add hl, de
    ld a, (hl)
    ld hl, #tyre_letters + TYRES ;; those of the aerodynamics
    call table_get
    ld b, #MENU_RAERO_X
    call menu_letter
    ld a, (menu_drawing)
    inc a
    cp #CAR_COUNT
    jr c, _mv_car
    ret

;; In: A = character, B = x, on the row. Modified: AF,BC,DE,HL,IY
menu_letter:
    ld (menu_text), a
    xor a
    ld (menu_text + 1), a
    ld hl, #menu_text
    jp menu_at

menu_texts:
    PANEL_TEXT 27, 4, ^/"RACE STRATEGY"/
    PANEL_TEXT 9, 99, ^!"UP/DOWN MOVE  LEFT/RIGHT CHANGE"!
    PANEL_TEXT MENU_NAME_X, MENU_HEAD_Y, ^/"RIVALS"/
    PANEL_TEXT 32, MENU_HEAD_Y, ^/"TYRE"/
    PANEL_TEXT 50, MENU_HEAD_Y, ^/"AERO"/
    PANEL_TEXT 2, 163, ^!"IN RACE  LEFT/RIGHT PUSH"!
    PANEL_TEXT 20, 173, ^/"DOWN PIT  UP PIT TYRE"/
    PANEL_TEXT 23, 189, ^/"SPACE TO THE GRID"/
    .db PANEL_END
menu_names:  .dw menu_circuit, menu_tyre, menu_aero
menu_circuit: .asciz "CIRCUIT"
menu_tyre:    .asciz "TYRE"
menu_aero:    .asciz "AERO"
menu_tyres:  .dw menu_soft, menu_medium, menu_hard
menu_soft:    .asciz "SOFT"
menu_medium:  .asciz "MEDIUM"
menu_hard:    .asciz "HARD"
menu_aeros:  .dw menu_fast, menu_middle, menu_curves
menu_fast:    .asciz "STRAIGHTS"
menu_middle:  .asciz "MIDDLE"
menu_curves:  .asciz "CORNERS"
menu_grip:    .asciz "GRIP"
menu_life:    .asciz "LIFE"
menu_speed:   .asciz "SPEED"
menu_corner:  .asciz "CORNER"
menu_laps:    .asciz "LAPS"
menu_wear:    .asciz "WEAR"
menu_cursor:  .asciz ">"
