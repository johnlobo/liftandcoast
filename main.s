.module game_main
.include "common.inc"
.include "generated/project.inc"
.globl cpct_drawSolidBox_asm

.area _DATA

;; ---- Car state ----
car_x::     .db 60          ; screen/world x (0..159)
car_y::     .db 100         ; screen/world y (0..199)
car_dir::   .db 0           ; current direction index 0..7
car_speed:: .db 0           ; current speed (0..MAX_SPEED)
car_pause:: .db 0           ; 1 = paused
prev_x::    .db 0
prev_y::    .db 0

;; ---- Waypoints around a small rectangular track (centerline) ----
;; Track: outer (10,20)-(150,180), inner hole; centerline ~ 8 points.
wp_count = 8
wp_x:: .db 40, 60, 60, 60, 40, 15, 15, 15
wp_y:: .db 25, 25, 100, 170, 170, 170, 100, 25
wp_idx:: .db 0

;; ---- Direction vectors for 8 directions: (dx, dy) ----
dir_dx:: .db 0, 1, 1, 1, 0, -1, -1, -1
dir_dy:: .db -1, -1, 0, 1, 1, 1, 0, -1

;; ---- Constants ----
MAX_SPEED   = 6
ACCEL       = 1
FRICTION    = 1
TURN_CLOSE  = 2          ; waypoint considered reached within this distance (sum of abs)
THRUST_DIST = 6          ; start coasting when closer than this

.area _CODE

_main::
    call fwk_project_init
    call fwk_video_init
    ld a, #0x00
    call fwk_video_clear_visible

    ;; Draw track once (static background)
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

    ;; initial prev car position
    ld a, (car_x)
    ld (prev_x), a
    ld a, (car_y)
    ld (prev_y), a

loop:
    call fwk_system_wait_frame

    ;; --- Pause toggle (P key) ---
    ;; (skip for simplicity: no input handling in prototype)

    ;; --- If paused, just render and loop ---
    ld a, (car_pause)
    or a
    jp nz, render

    ;; --- Autonomous drive: steer toward current waypoint ---
    ;; Load current waypoint coords
    ld a, (wp_idx)
    ld c, a
    ld b, #0
    ld hl, #wp_x
    add hl, bc
    ld a, (hl)
    ld (cur_wx), a
    ld hl, #wp_y
    add hl, bc
    ld a, (hl)
    ld (cur_wy), a

    ;; dx = wx - car_x, dy = wy - car_y
    ld a, (cur_wx)
    ld b, a
    ld a, (car_x)
    sub b               ; a = car_x - wx  (we want wx - car_x, fix sign)
    neg
    ld (dx), a
    ld a, (cur_wy)
    ld b, a
    ld a, (car_y)
    sub b
    neg
    ld (dy), a

    ;; desired direction from (dx,dy)
    call compute_desired_dir   ; result in A
    ld (desired_dir), a

    ;; turn current dir toward desired dir by one step if moving or always
    ld a, (car_dir)
    ld b, a
    ld a, (desired_dir)
    sub b                       ; diff = desired - current (signed, mod 8)
    ;; normalize to -4..3
    cp #128
    jr c, _td_pos
    add #8
_td_pos:
    ;; now diff in A, range -4..3 (if >=4 treat as turn other way). Simplify: if diff>4 subtract 8
    cp #5
    jr c, _td_ok1
    sub #8
_td_ok1:
    cp #-4
    jr nc, _td_ok2
    add #8
_td_ok2:
    ;; decide turn
    ld b, a
    or a
    jr z, _no_turn
    ;; if diff > 0 turn +1, else -1
    bit 7, b
    jr nz, _turn_left
    ;; turn right: dir++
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

    ;; distance (abs dx + abs dy) for waypoint advance and thrust
    ld a, (dx)
    call abs_a
    ld b, a
    ld a, (dy)
    call abs_a
    add b
    ld (dist), a

    ;; advance waypoint if close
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

    ;; thrust: accelerate if not too close
    ld a, (dist)
    cp #THRUST_DIST
    jr c, _coast
    ;; accelerate
    ld a, (car_speed)
    cp #MAX_SPEED
    jr nc, _spd_ok
    inc a
    ld (car_speed), a
_spd_ok:
    jr _phys_done
_coast:
    ;; friction only
    ld a, (car_speed)
    or a
    jr z, _phys_done
    dec a
    ld (car_speed), a
_phys_done:

    ;; friction when no thrust? apply always a bit
    ;; (already handled: coast decrements; thrust path skips friction)
    ;; Apply friction in thrust path too: none for simplicity

    ;; move car according to dir and speed
    ld a, (car_speed)
    or a
    jr z, _no_move
    ld b, a
    ld a, (car_dir)
    ld c, a
    ;; dx step = dir_dx[dir] * speed
    ld hl, #dir_dx
    ld d, #0
    ld e, c
    add hl, de
    ld a, (hl)
    ;; multiply by speed b
    ld e, a
    ld a, b
    ;; signed multiply small: if e<0 negate result
    bit 7, e
    jr z, _pos_dx
    neg
    ld d, a
    ld a, e
    neg
    ld e, a
    ld a, d
    neg
    jr _dx_done
_pos_dx:
    ld d, a
    ld a, e
    ; multiply a*d? Actually e is 0/1 for dirs; speed in d
    ld a, d
_dx_done:
    ;; simplify: dir_dx is -1/0/1, so step = dir_dx * speed
    ;; redo cleanly:
    nop
_no_move:

    ;; Redo movement cleanly with tables
    ld a, (car_speed)
    or a
    jr z, _skip_move
    ld b, a                  ; b = speed
    ld a, (car_dir)
    ld c, a
    ;; x += dir_dx[dir] * speed
    ld hl, #dir_dx
    ld d, #0
    ld e, c
    add hl, de
    ld a, (hl)               ; -1/0/1
    ;; multiply by b
    ld h, a
    or a
    jr z, _mx0
    jr nc, _mxpos            ; if a>=0 (signed? a is -1/0/1; jr nc means a>=0 unsigned, -1=255 so nc false) -> handle
    ;; a is -1 (255 unsigned): step = -speed
    ld a, (car_x)
    sub b
    ld (car_x), a
    jr _mx0
_mxpos:
    ld a, (car_x)
    add b
    ld (car_x), a
_mx0:
    ;; y
    ld hl, #dir_dy
    ld d, #0
    ld e, c
    add hl, de
    ld a, (hl)
    ld h, a
    or a
    jr z, _my0
    bit 7, h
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

    ;; clamp to screen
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
    ;; erase previous car position (4x4) with road color 0x55
    ld a, (prev_y)
    ld l, a
    ld h, #0
    ld a, (prev_x)
    ld c, a
    ld a, (prev_y)
    ld l, a
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    ld b, #4
    ld c, #4
    ld a, #0x55
    call cpct_drawSolidBox_asm

    ;; update prev = current
    ld a, (car_x)
    ld (prev_x), a
    ld a, (car_y)
    ld (prev_y), a

    ;; draw car as 4x4 box (pen 0xFF)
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

;; ---- helpers ----
abs_a:
    bit 7, a
    ret z
    neg
    ret

compute_desired_dir:
    ;; input: (dx),(dy) signed bytes. output A = 0..7
    ld a, (dx)
    ld b, a
    ld a, (dy)
    ld c, a
    ;; handle zero
    ld a, b
    or a
    jr nz, _cdd_nz
    ld a, c
    or a
    jr nz, _cdd_nz
    ld a, (car_dir)
    ret
_cdd_nz:
    ;; ax=|dx|, ay=|dy|
    ld a, b
    call abs_a
    ld (ax), a
    ld a, c
    call abs_a
    ld (ay), a

    ;; determine quadrant and octant
    ;; if ax >= 2*ay -> horizontal dominant
    ld a, (ay)
    add a
    ld d, a
    ld a, (ax)
    cp d
    jr nc, _horiz_dominant

    ;; vertical dominant: ay >= 2*ax?
    ld a, (ax)
    add a
    ld d, a
    ld a, (ay)
    cp d
    jr nc, _vert_dominant

    ;; diagonal: both comparable
    ;; up/right etc based on signs
    jr _diag

_horiz_dominant:
    ;; dx sign determines E(2) or W(6); refine by dy sign for NE/SE or NW/SW? horizontal dominant => E or W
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
    ;; dx>=0?
    ld a, b
    bit 7, a
    jr nz, _left_half
    ;; right half: dy>=0? SE(3) : NE(1)
    ld a, c
    bit 7, a
    jr nz, _ne
    ld a, #3
    ret
_ne:
    ld a, #1
    ret
_left_half:
    ;; dy>=0? SW(5) : NW(7)
    ld a, c
    bit 7, a
    jr nz, _nw
    ld a, #5
    ret
_nw:
    ld a, #7
    ret

;; ---- temp vars ----
cur_wx:: .db 0
cur_wy:: .db 0
dx:: .db 0
dy:: .db 0
desired_dir:: .db 0
dist:: .db 0
ax:: .db 0
ay:: .db 0