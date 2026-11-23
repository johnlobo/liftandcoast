.module game_main
.include "common.inc"
.include "generated/project.inc"
.globl cpct_drawSolidBox_asm

.area _DATA

car_x::     .db 60
car_y::     .db 100
car_dir::   .db 0
car_speed:: .db 0

wp_count = 8
wp_x:: .db 40, 60, 60, 60, 40, 15, 15, 15
wp_y:: .db 25, 25, 100, 170, 170, 170, 100, 25
wp_idx:: .db 0

dir_dx:: .db 0, 1, 1, 1, 0, -1, -1, -1
dir_dy:: .db -1, -1, 0, 1, 1, 1, 0, -1

MAX_SPEED   = 6
ACCEL       = 1
TURN_CLOSE  = 8
THRUST_DIST = 6

cur_wx:: .db 0
cur_wy:: .db 0
dx:: .db 0
dy:: .db 0
desired_dir:: .db 0
dist:: .db 0
ax:: .db 0
ay:: .db 0

.area _CODE

_main::
    call fwk_project_init
    call fwk_video_init
    ld a, #0x00
    call fwk_video_clear_visible

loop:
    call fwk_system_wait_frame

    ;; --- Autonomous drive ---
    ld a, (wp_idx)
    ld c, a
    ld hl, #wp_x
    add hl, bc
    ld a, (hl)
    ld (cur_wx), a
    ld hl, #wp_y
    add hl, bc
    ld a, (hl)
    ld (cur_wy), a

    ld a, (cur_wx)
    ld b, a
    ld a, (car_x)
    sub b
    neg
    ld (dx), a
    ld a, (cur_wy)
    ld b, a
    ld a, (car_y)
    sub b
    neg
    ld (dy), a

    call compute_desired_dir
    ld (desired_dir), a

    ld a, (car_dir)
    ld b, a
    ld a, (desired_dir)
    sub b
    cp #128
    jr c, _td_pos
    add #8
_td_pos:
    cp #5
    jr c, _td_ok1
    sub #8
_td_ok1:
    cp #-4
    jr nc, _td_ok2
    add #8
_td_ok2:
    ld b, a
    or a
    jr z, _no_turn
    bit 7, b
    jr nz, _turn_left
    ld a, (car_dir)
    inc a
    and #7
    ld (car_dir), a
    jr _no_turn
_turn_left:
    ld a, (car_dir)
    dec a
    and #7
    ld (car_dir), a
_no_turn:

    ld a, (dx)
    call abs_a
    ld b, a
    ld a, (dy)
    call abs_a
    add b
    ld (dist), a

    ld a, (dist)
    cp #TURN_CLOSE
    jr nc, _no_advance
    ld a, (wp_idx)
    inc a
    cp #wp_count
    jr c, _wa_ok
    xor a
_wa_ok:
    ld (wp_idx), a
_no_advance:

    ld a, (dist)
    cp #THRUST_DIST
    jr c, _coast
    ld a, (car_speed)
    cp #MAX_SPEED
    jr nc, _spd_ok
    inc a
    ld (car_speed), a
_spd_ok:
    jr _phys_done
_coast:
    ld a, (car_speed)
    or a
    jr z, _phys_done
    dec a
    ld (car_speed), a
_phys_done:

    ld a, (car_speed)
    or a
    jr z, _skip_move
    ld b, a
    ld a, (car_dir)
    ld c, a
    ld hl, #dir_dx
    ld d, #0
    ld e, c
    add hl, de
    ld a, (hl)
    or a
    jr z, _mx0
    bit 7, a
    jr nz, _mxneg
    ld a, (car_x)
    add b
    ld (car_x), a
    jr _mx0
_mxneg:
    ld a, (car_x)
    sub b
    ld (car_x), a
_mx0:
    ld hl, #dir_dy
    ld d, #0
    ld e, c
    add hl, de
    ld a, (hl)
    or a
    jr z, _my0
    bit 7, a
    jr nz, _myneg
    ld a, (car_y)
    add b
    ld (car_y), a
    jr _my0
_myneg:
    ld a, (car_y)
    sub b
    ld (car_y), a
_my0:
_skip_move:

    ;; clamp
    ld a, (car_x)
    cp #10
    jr nc, _cx_lo_ok
    ld a, #10
    ld (car_x), a
_cx_lo_ok:
    ld a, (car_x)
    cp #70
    jr c, _cx_hi_ok
    ld a, #69
    ld (car_x), a
_cx_hi_ok:
    ld a, (car_y)
    cp #20
    jr nc, _cy_lo_ok
    ld a, #20
    ld (car_y), a
_cy_lo_ok:
    ld a, (car_y)
    cp #180
    jr c, _cy_hi_ok
    ld a, #179
    ld (car_y), a
_cy_hi_ok:

render:
    ld a, #0x00
    call fwk_video_clear_visible

    ld hl, #20
    ld c, #10
    call fwk_video_get_ptr
    ex de, hl
    ld b, #160
    ld c, #60
    ld a, #0x55
    call cpct_drawSolidBox_asm

    ld hl, #40
    ld c, #25
    call fwk_video_get_ptr
    ex de, hl
    ld b, #120
    ld c, #30
    ld a, #0x00
    call cpct_drawSolidBox_asm

    ld a, (car_y)
    ld l, a
    ld h, #0
    ld a, (car_x)
    ld c, a
    ld a, (car_y)
    ld l, a
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    ld b, #4
    ld c, #4
    ld a, #0xAA
    call cpct_drawSolidBox_asm

    jp loop

abs_a:
    bit 7, a
    ret z
    neg
    ret

compute_desired_dir:
    ld a, (dx)
    ld b, a
    ld a, (dy)
    ld c, a
    ld a, b
    or a
    jr nz, _cdd_nz
    ld a, c
    or a
    jr nz, _cdd_nz
    ld a, (car_dir)
    ret
_cdd_nz:
    ld a, b
    call abs_a
    ld (ax), a
    ld a, c
    call abs_a
    ld (ay), a
    ld a, (ay)
    add a
    ld d, a
    ld a, (ax)
    cp d
    jr nc, _horiz_dominant
    ld a, (ax)
    add a
    ld d, a
    ld a, (ay)
    cp d
    jr nc, _vert_dominant
    jr _diag
_horiz_dominant:
    ld a, b
    bit 7, a
    jr nz, _w
    ld a, #2
    ret
_w:
    ld a, #6
    ret
_vert_dominant:
    ld a, c
    bit 7, a
    jr nz, _n
    ld a, #4
    ret
_n:
    ld a, #0
    ret
_diag:
    ld a, b
    bit 7, a
    jr nz, _left_half
    ld a, c
    bit 7, a
    jr nz, _ne
    ld a, #3
    ret
_ne:
    ld a, #1
    ret
_left_half:
    ld a, c
    bit 7, a
    jr nz, _nw
    ld a, #5
    ret
_nw:
    ld a, #7
    ret