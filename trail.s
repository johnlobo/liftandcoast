;; The slipstream trail: streaks behind each car while it has slipstream.
.module game_trail
.include "common.inc"

.area _CODE

;; Take the trails off the screen. Called before the cars are drawn, so that whatever
;; drives over them now is painted whole again. Modified: AF,BC,DE,HL
trail_erase::
    ld hl, #trails
    ld b, #CAR_COUNT
_te_car:
    push bc
    push hl
    ld a, (hl)
    or a
    jr z, _te_next
    ld (hl), #0
    inc hl
    ld e, (hl)                   ;; x
    inc hl
    ld h, (hl)                   ;; y
    ld l, e
    ld bc, #(CAR_H * 256 + CAR_W)
    call wipe
_te_next:
    pop hl
    ld de, #TRAIL_SIZE
    add hl, de
    pop bc
    djnz _te_car
    ret

;; Draw the trails of the cars, as they are on screen: called after the cars are drawn.
;; Modified: AF,BC,DE,HL,IX,IY
trail_draw::
    ld ix, #cars
    ld hl, #trails
    ld b, #CAR_COUNT
_tw_car:
    ld (trail_ptr), hl
    push bc
    push hl
    call trail_one
    pop hl
    ld de, #TRAIL_SIZE
    add hl, de
    ld bc, #CAR_SIZE
    add ix, bc
    pop bc
    djnz _tw_car
    ret

;; That of the car of IX, noted in the record at trail_ptr. Only on a straight, far enough
;; from its corner for the asphalt to be behind, and where no other car is. Steady while a
;; car ahead gives the slipstream, it blinks in the time left once that car is gone.
;; Modified: AF,BC,DE,HL,IY
trail_one:
    ld a, CAR_SLIP(ix)
    or a
    ret z
    cp #SLIP_TIME                ;; refreshed in the last frame: the car is there
    jr nc, _td_steady
    ld a, (fwk_system_frame_count)
    and #TRAIL_BLINK
    ret z
_td_steady:
    ld a, CAR_PIT(ix)
    or CAR_PLACE(ix)
    or CAR_TURN(ix)
    or CAR_SHIFT(ix)
    ret nz
    ld a, CAR_SPEED(ix)
    or a
    ret z
    ld a, CAR_FUEL(ix)           ;; an empty tank gets nothing from the slipstream
    or CAR_FUEL+1(ix)
    ret z
    ld a, CAR_FROM(ix)           ;; lines driven along this straight
    sub CAR_DIST(ix)
    ret c
    cp #TRAIL_CLEAR
    ret c
    ld a, CAR_DRAWN_DIR(ix)
    ld c, a
    and #3
    ret nz                       ;; diagonal
    ld d, CAR_PREV_X(ix)
    ld e, CAR_PREV_Y(ix)         ;; D = x, E = y of the trail: one car length behind
    ld a, c
    cp #DIR_WEST
    jr z, _td_west
    cp #DIR_S
    jr z, _td_south
    or a
    jr z, _td_north
    ld a, d                      ;; east
    sub #CAR_W
    ld d, a
    jr _td_free
_td_west:
    ld a, d
    add a, #CAR_W
    ld d, a
    jr _td_free
_td_south:
    ld a, e
    sub #CAR_H
    ld e, a
    jr _td_free
_td_north:
    ld a, e
    add a, #CAR_H
    ld e, a
_td_free:
    ;; Not over another car; its own is a whole car away
    ld iy, #cars
    ld b, #CAR_COUNT
_td_car:
    push de
    ld a, CAR_PREV_X(iy)
    ld e, d
    call axis_distance
    pop de
    cp #CAR_W
    jr nc, _td_next
    ld a, CAR_PREV_Y(iy)
    call axis_distance
    cp #CAR_H
    ret c
_td_next:
    push de
    ld de, #CAR_SIZE
    add iy, de
    pop de
    djnz _td_car

    ld a, d
    ld (trail_x), a
    ld a, e
    ld (trail_y), a
    ld hl, (trail_ptr)
    ld (hl), #1
    inc hl
    ld (hl), d
    inc hl
    ld (hl), e
    ld a, CAR_DRAWN_DIR(ix)
    and #DIR_HORIZONTAL
    jr z, _td_upright
    ;; Horizontal: asphalt, then three white lines
    ld a, #ASPHALT_BYTE
    ld bc, #(CAR_H * 256 + CAR_W)
    ld l, #0
    call trail_box
    ld a, #TEXT_BYTE
    ld bc, #(1 * 256 + CAR_W)
    ld l, #1
    call trail_box
    ld a, #TEXT_BYTE
    ld bc, #(1 * 256 + CAR_W)
    ld l, #4
    call trail_box
    ld a, #TEXT_BYTE
    ld bc, #(1 * 256 + CAR_W)
    ld l, #6
    jr trail_box
    ;; Vertical: a white line of one pixel at each side
_td_upright:
    ld a, #TRAIL_LEFT_BYTE
    ld bc, #(CAR_H * 256 + 1)
    ld l, #0
    call trail_box
    ld hl, #trail_x
    inc (hl)
    ld a, #TRAIL_RIGHT_BYTE
    ld bc, #(CAR_H * 256 + 1)
    ld l, #0
    call trail_box
    ld hl, #trail_x
    dec (hl)
    ret

;; Solid box of byte A, B lines high and C bytes wide, at (trail_x, trail_y + L).
;; Modified: AF,BC,DE,HL
trail_box:
    push af
    push bc
    ld a, (trail_y)
    add a, l
    ld l, a
    ld h, #0
    ld a, (trail_x)
    ld c, a
    call fwk_video_get_ptr
    ex de, hl                    ;; DE = screen address
    pop bc
    pop af
    jp cpct_drawSolidBox_asm
