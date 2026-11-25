;; Panel and HUD: boxes, texts, places, bars, tyre and pit items, title.
.module game_hud
.include "common.inc"

.area _CODE

;; In: HL = list of solid boxes. Modified: AF,BC,DE,HL
boxes_draw::
    ld a, (hl)
    cp #PANEL_END
    ret z
    ld c, a                      ;; x
    inc hl
    ld e, (hl)                   ;; y
    inc hl
    push hl
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop hl
    ld c, (hl)                   ;; width
    inc hl
    ld b, (hl)                   ;; height
    inc hl
    ld a, (hl)                   ;; solid byte
    inc hl
    push hl
    call cpct_drawSolidBox_asm
    pop hl
    jr boxes_draw

;; Static part of the panel: solid boxes and texts of two tables.
;; Modified: AF,BC,DE,HL,IX,IY
panel_draw::
    call fwk_text_init
    ld hl, #panel_boxes
    call boxes_draw
    ld hl, #panel_texts
_pd_text:
    ld a, (hl)
    cp #PANEL_END
    ret z
    ld c, a
    inc hl
    ld e, (hl)
    inc hl
    push hl
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    pop iy                       ;; text
    push iy
    call fwk_text_draw
    pop hl
_pd_skip:
    ld a, (hl)
    inc hl
    or a
    jr nz, _pd_skip
    jr _pd_text

circuit_clear::
    PANEL_BOX 0, 0, 40, 158, GRASS_BYTE
    PANEL_BOX 40, 0, 40, 158, GRASS_BYTE
    .db PANEL_END
panel_boxes:
    PANEL_BOX 0, 158, 40, 1, PANEL_LINE
    PANEL_BOX 40, 158, 40, 1, PANEL_LINE
    PANEL_BOX 40, 160, 1, 39, PANEL_LINE
    PANEL_BOX 1, 161, 3, 9, TEAM_0
    .db PANEL_END
panel_texts:
    PANEL_TEXT 1, 174, ^/"FUEL"/
    PANEL_TEXT 1, 187, ^/"TYRE"/
    PANEL_TEXT 42, 174, ^/"BOX"/
    PANEL_TEXT 56, 174, ^/"TYRE"/
    PANEL_TEXT 69, 174, ^/"AERO"/
    .db PANEL_END

;; Place numbers, and everything else of the HUD to be drawn. Modified: AF,BC,DE,HL,IX,IY
hud_init::
    ld hl, #hud_drawn
    ld b, #HUD_ITEMS
_hi_item:
    ld (hl), #HUD_NONE
    inc hl
    djnz _hi_item
    ld iy, #hud_places
    ld c, #HUD_X
    ld hl, #HUD_CELL_Y
    call fwk_video_get_ptr
    jp fwk_text_draw

;; Check one item of the HUD in each frame and draw it if it has changed: the four
;; places and the title, unless a title is being written. Modified: AF,BC,DE,HL,IX,IY
hud_update::
    call hud_glyph
    ret nz
    ld a, (hud_item)
    inc a
    cp #HUD_ITEMS
    jr c, _hu_item
    xor a
_hu_item:
    ld (hud_item), a
    cp #CAR_COUNT
    jp z, hud_title
    cp #HUD_TYRE
    jp nc, hud_tyre
    cp #HUD_PUSH
    jp nc, hud_push
    cp #CAR_COUNT
    jp nc, hud_bar
    ld (hud_cell), a
    ld hl, #order
    call table_get
    ld c, a                      ;; C = number of the car in this place
    call car_ix
    call hud_lap
    add a, a
    add a, a
    or c
    call hud_changed
    ret z
    ;; Swatch of its team, and its lap
    ld a, c
    ld hl, #team_bytes
    call table_get
    push af
    ld hl, #HUD_CELL_Y
    ld a, #HUD_SWATCH
    call hud_ptr
    ex de, hl
    pop af
    push ix
    ld bc, #(HUD_SWATCH_H * 256 + HUD_SWATCH_W)
    call cpct_drawSolidBox_asm
    ld hl, #HUD_LAP_Y
    ld a, #HUD_SWATCH + HUD_SWATCH_W + 1
    call hud_ptr
    push hl
    ex de, hl
    xor a
    ld bc, #(HUD_DIGIT_H * 256 + HUD_DIGIT_W * 2)
    call cpct_drawSolidBox_asm
    pop hl
    pop ix
    push hl
    call hud_lap
    pop hl
    jp fwk_text_draw_small_u8

;; Box of one push mode: lit when it is the active one
hud_push:
    sub #HUD_PUSH
    ld c, a                      ;; C = mode
    ld a, (push_mode)
    sub c
    jr z, _hp_active
    ld a, #1
_hp_active:
    xor #1                       ;; 1 when active
    ld b, a
    call hud_changed
    ret z
    push bc
    call hud_push_x
    ld l, #HUD_PUSH_Y
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    pop bc
    push bc
    ld a, b
    or a
    ld a, #FUEL_BYTE
    jr nz, _hp_frame
    ld a, #FUEL_EMPTY_BYTE
_hp_frame:
    ld bc, #(HUD_PUSH_H * 256 + HUD_PUSH_W)
    call cpct_drawSolidBox_asm
    pop bc
    push bc
    ld a, b
    or a
    jr nz, _hp_text
    call hud_push_x
    inc c
    ld hl, #(HUD_PUSH_Y + 1)
    call fwk_video_get_ptr
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_PUSH_W - 2)
    call cpct_drawSolidBox_asm
_hp_text:
    pop bc
    push bc
    ld a, c                      ;; names of 4 characters and a 0
    add a, a
    add a, a
    add a, c
    ld e, a
    ld d, #0
    ld hl, #push_names
    add hl, de
    push hl
    call hud_push_x
    inc c
    ld hl, #(HUD_PUSH_Y + 1)
    call fwk_video_get_ptr
    pop iy
    pop bc
    jp fwk_text_draw

;; In: C = mode. Out: C = x of its box. Modified: AF
hud_push_x:
    ld a, c
    add a, a                     ;; * 12
    add a, c
    add a, a
    add a, a
    add a, #HUD_PUSH_X
    ld c, a
    ret

;; Fuel of the car in a place: a bar of HUD_BAR_W bytes, red when only one is left
hud_bar:
    ld ix, #cars                 ;; the player
    call fuel_level
    ld de, #(HUD_BAR_X * 256 + HUD_BAR_Y)
    ld hl, #(HUD_BAR_W * 256 + FUEL_BYTE)
    jp bar_draw

;; Out: C = fuel of the car of IX in bytes of the bar, rounded up. Modified: AF,HL
fuel_level::
    ld a, CAR_FUEL(ix)
    add a, #0xFF                 ;; carry when the low byte is not 0
    ld a, CAR_FUEL+1(ix)
    adc a, #0
    ld c, #0
_hb_level:
    or a
    ret z
    inc c
    ld hl, #fuel_bar
    sub (hl)
    jr nc, _hb_level
    ret

;; Letter and wear of the tyres of the player
hud_tyre:
    ld ix, #cars
    cp #HUD_BOX
    jr z, hud_box
    cp #HUD_NEXT
    jr z, hud_next_tyre
    cp #HUD_AERO
    jr z, hud_aero
    cp #HUD_TYRE
    jp nz, _ht_bar
    ld a, CAR_TYRE(ix)
    ld bc, #(HUD_TYRE_X * 256 + HUD_TYRE_Y)
hud_letter:
    push bc
    call hud_changed
    pop bc
    ret z
    ld hl, #tyre_letters
    call table_get
    ld (hud_char), a
    ld l, c
    ld h, #0
    ld c, b
    call fwk_video_get_ptr
    push hl
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_CHAR_W)
    call cpct_drawSolidBox_asm
    pop hl
    ld iy, #hud_char
    jp fwk_text_draw

hud_aero:
    ld a, CAR_AERO(ix)
    add a, #TYRES                ;; its letters follow those of the tyres
    ld bc, #(HUD_AERO_X * 256 + HUD_AERO_Y)
    jr hud_letter

hud_next_tyre:
    ld a, CAR_NEXT(ix)
    ld bc, #(HUD_NEXT_X * 256 + HUD_NEXT_Y)
    jr hud_letter

;; Whether the player asks for the pit, NO or YES, or has stopped already, OK
hud_box:
    ld a, CAR_BOX(ix)
    or a
    jr nz, _hx_value
    ld a, CAR_STOPS(ix)
    or a
    jr z, _hx_value
    ld a, #2
_hx_value:
    call hud_changed
    ret z
    ld c, a
    ld hl, #box_bytes
    call table_get
    push bc
    push af
    ld hl, #HUD_BOX_Y
    ld c, #HUD_BOX_X
    call fwk_video_get_ptr
    ex de, hl
    pop af
    ld bc, #(HUD_PUSH_H * 256 + HUD_BOX_W)
    call cpct_drawSolidBox_asm
    pop bc
    ld a, c
    add a, a
    add a, a
    ld e, a
    ld d, #0
    ld iy, #box_texts
    add iy, de
    ld hl, #(HUD_BOX_Y + 1)
    ld c, #HUD_BOX_X + 1
    call fwk_video_get_ptr
    jp fwk_text_draw

_ht_bar:
    ld a, #TYRE_LIFE
    sub CAR_WEAR+1(ix)
    ld c, a
    ld de, #(HUD_WEAR_X * 256 + HUD_WEAR_Y)
    ld hl, #(TYRE_LIFE * 256 + TYRE_BYTE)

;; Bar of the current item, red when only one byte is left.
;; In: C = level, D = x, E = y, H = width, L = solid byte. Modified: AF,BC,DE,HL
bar_draw:
    ld a, c
    cp h
    jr c, _bd_fits
    ld a, h
_bd_fits:
    ld c, a
    push de
    push hl
    call hud_changed
    pop hl
    pop de
    ret z
    push hl
    push bc
    ld c, d
    ld l, e
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop bc
    pop hl
    ld a, c
    or a
    jr z, _bd_empty
    push hl
    push bc
    push de
    cp #2
    ld a, l
    jr nc, _bd_colour
    ld a, #FUEL_LOW_BYTE
_bd_colour:
    ld b, #HUD_BAR_H
    call cpct_drawSolidBox_asm
    pop de
    pop bc
    pop hl
_bd_empty:
    ld a, h
    sub c
    ret z
    ld l, c
    ld h, #0
    add hl, de
    ex de, hl
    ld c, a
    ld b, #HUD_BAR_H
    ld a, #FUEL_EMPTY_BYTE
    jp cpct_drawSolidBox_asm

;; LAP of the leader, FINISH from the chequered flag or PRESS ANY KEY before the race: noted here, written by hud_glyph
hud_title:
    ld a, (order)
    call car_ix
    call hud_lap
    ld c, a
    ld a, (waiting)
    or a
    jr z, _ht_race
    ld a, (fwk_system_frame_count)
    and #HUD_BLINK               ;; the message and the name of the circuit in turns
    ld a, #HUD_PRESS
    jr nz, _ht_lap
    ld a, (circuit_number)
    add a, #HUD_NAME
    jr _ht_lap
_ht_race:
    ld a, (finished)
    or a
    ld a, c
    jr z, _ht_lap
    ld a, #HUD_FINISH
_ht_lap:
    call hud_changed
    ret z
    ld hl, #hud_finish
    cp #HUD_FINISH
    jr z, _ht_start
    ld hl, #hud_press
    cp #HUD_PRESS
    jr z, _ht_start
    ld hl, (circuit_name)
    cp #HUD_NAME
    jr nc, _ht_start
    ld hl, #hud_lap_digits
    call two_digits
    ld hl, #hud_lap_text
_ht_start:
    ld (hud_next), hl
    ld a, #HUD_TITLE_X
    ld (hud_next_x), a
    ret

;; Write one character of the title: a whole one does not fit in a frame.
;; Out: Z when there was none left. Modified: AF,BC,DE,HL,IX,IY
hud_glyph:
    ld hl, (hud_next)
    ld a, (hl)
    or a
    ret z
    inc hl
    ld (hud_next), hl
    ld (hud_char), a
    ld a, (hud_next_x)
    ld c, a
    add a, #HUD_CHAR_W
    ld (hud_next_x), a
    ld hl, #HUD_TITLE_Y
    call fwk_video_get_ptr
    push hl
    ex de, hl
    xor a                        ;; GRASS_BYTE
    ld bc, #(HUD_TEXT_H * 256 + HUD_CHAR_W)
    call cpct_drawSolidBox_asm
    pop hl
    ld iy, #hud_char
    call fwk_text_draw
    or #1                        ;; NZ
    ret

;; Out: A = lap of the car of IX to show, 1 to 9. Modified: F
hud_lap:
    ld a, CAR_LAP(ix)
    or a
    jr nz, _hl_max
    inc a
_hl_max:
    cp #LAPS_MAX
    ret c
    ld a, #LAPS_MAX
    ret

;; Write A, 0 to 99, at HL as two characters, the first a space if 0. Modified: AF,BC
two_digits::
    ld b, #0x30
_2d_tens:
    sub #10
    jr c, _2d_units
    inc b
    jr _2d_tens
_2d_units:
    add a, #(10 + 0x30)
    ld c, a
    ld a, b
    cp #0x30
    jr nz, _2d_store
    ld a, #0x20
_2d_store:
    ld (hl), a
    inc hl
    ld (hl), c
    dec hl
    ret

;; In: A = new value of the current item. Out: Z when it is already drawn; it is noted
;; otherwise. Modified: F,DE,HL
hud_changed:
    push af
    ld a, (hud_item)
    ld e, a
    ld d, #0
    ld hl, #hud_drawn
    add hl, de
    pop af
    cp (hl)
    ld (hl), a
    ret

;; In: HL = y, A = x inside the cell hud_cell. Out: HL = screen address.
;; Modified: AF,C,DE
hud_ptr:
    ld c, a
    ld a, (hud_cell)
    add a, a                     ;; * HUD_CELL_W
    ld e, a
    add a, a
    add a, a
    add a, e
    add a, c
    add a, #HUD_X
    ld c, a
    jp fwk_video_get_ptr
