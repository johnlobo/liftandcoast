;; Drawing: track, cars, finish line.
.module game_draw
.include "common.inc"

.area _CODE

;; Call HL with IX on every car. The routine may modify AF,BC,DE,HL,IY.
cars_each::
    ld (_ce_call + 1), hl
    ld ix, #cars
    ld b, #CAR_COUNT
_ce_next:
    push bc
_ce_call:
    call 0                       ;; address written above
    ld de, #CAR_SIZE
    add ix, de
    pop bc
    djnz _ce_next
    ret

;; Paint the boxes of the circuit, then its corners. Modified: AF,BC,DE,HL
track_draw::
    ld hl, (circuit_boxes)
    call boxes_draw
    ld hl, (circuit_corners)
_td_corner:
    ld a, (hl)
    or a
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
    ld a, (hl)
    inc hl
    push hl
    ld h, (hl)
    ld l, a                      ;; HL = tile
    call cpct_drawSprite_asm
    pop hl
    inc hl
    jr _td_corner

;; Draw the car of IX and wipe only the edges it uncovers, so it is never missing
;; from the screen. The sprites are opaque and cars never leave the asphalt nor
;; overlap. Modified: AF,BC,DE,HL
car_draw::
    ld l, CAR_X(ix)
    ld h, CAR_Y(ix)
    call car_ptr
    ld a, CAR_DIR(ix)
    ld CAR_DRAWN_DIR(ix), a
    add a, a                     ;; * 16, the bytes of a sprite (CAR_W * CAR_H)
    add a, a
    add a, a
    add a, a
    ld l, a
    ld h, #0
    push de
    ld e, CAR_SPRITES(ix)
    ld d, CAR_SPRITES+1(ix)
    add hl, de
    pop de
    ld bc, #(CAR_H * 256 + CAR_W)
    call cpct_drawSprite_asm

    ;; Column uncovered by a move of 1 byte
    ld a, CAR_X(ix)
    sub CAR_PREV_X(ix)
    jr z, _cw_rows
    ld l, CAR_PREV_X(ix)
    jp p, _cw_column             ;; moved right: the old first column
    ld a, l
    add a, #(CAR_W - 1)
    ld l, a
_cw_column:
    ld h, CAR_PREV_Y(ix)
    ld bc, #(CAR_H * 256 + 1)
    call wipe

    ;; Rows uncovered by a move of 1 or 2 lines
_cw_rows:
    ld a, CAR_Y(ix)
    sub CAR_PREV_Y(ix)
    jr z, _cw_done
    ld h, CAR_PREV_Y(ix)
    jp p, _cw_row                ;; moved down: the old first rows
    neg
    ld b, a
    ld a, h
    add a, #CAR_H
    sub b
    ld h, a
    ld a, b
_cw_row:
    ld b, a
    ld c, #CAR_W
    ld l, CAR_PREV_X(ix)
    call wipe
_cw_done:
    ld a, CAR_X(ix)
    ld CAR_PREV_X(ix), a
    ld a, CAR_Y(ix)
    ld CAR_PREV_Y(ix), a
    ret

;; Asphalt box, with the finish line where it covers it.
;; In: L = x, H = y, B = height, C = width. Modified: AF,BC,DE,HL
wipe::
    push hl
    push bc
    call car_ptr
    pop bc
    push bc
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    pop bc
    pop hl
    ld a, (line_x)
    sub l
    ret c
    cp c
    ret nc                       ;; the box does not reach the column of the line
    ld a, h
    cp #PIT_LINE_Y
    ret c                        ;; the rest of the track is above it
;; Chequered line, 1 byte wide. In: H = y, B = height. Modified: AF,BC,DE,HL
line_draw::
    ld a, (line_x)
    ld l, a
    push bc
    push hl
    call car_ptr
    pop hl
    pop bc
    ex de, hl                    ;; HL = screen address, D = y
_ld_row:
    ld a, d
    and #LINE_SQUARE
    ld a, #LINE_BYTE_0
    jr z, _ld_put
    ld a, #LINE_BYTE_1
_ld_put:
    ld (hl), a
    inc d
    ld a, h                      ;; next screen line
    add a, #8
    ld h, a
    jr nc, _ld_next
    ld a, l
    add a, #0x50
    ld l, a
    ld a, h
    adc a, #0xC0
    ld h, a
_ld_next:
    djnz _ld_row
    ret

;; In: L = x, H = y. Out: DE = screen address. Modified: AF,C,HL
car_ptr:
    ld c, l
    ld l, h
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    ret
