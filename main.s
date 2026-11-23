.module game_main
.include "common.inc"
.include "generated/project.inc"

.area _DATA

;; Position in 8.8 fixed point; car_x and car_y are the integer parts, in bytes
;; and lines.
car_x_frac:: .db 0
car_x::     .db CAR_START_X
car_y_frac:: .db 0
car_y::     .db CAR_START_Y
car_dir::   .db CAR_START_DIR
car_speed:: .db MIN_SPEED
prev_x::    .db CAR_START_X      ;; where the car is drawn on screen
prev_y::    .db CAR_START_Y
drawn_dir:: .db CAR_START_DIR
wp_idx::    .db CAR_START_WP

ax:     .db 0                    ;; |target x - car_x|, bytes
ay:     .db 0                    ;; |target y - car_y|, lines
sign_x: .db 0                    ;; 1 when the target is to the left
sign_y: .db 0                    ;; 1 when the target is above

.area _CODE

;; Clockwise lap: one waypoint per corner, since the car lifts at every one. It must
;; stay on the asphalt driving between these points.
wp_x:: .db 60, 60, 15, 15
wp_y:: .db 26, 158, 158, 26

;; 8.8 displacement of one speed step, per direction: N, NE, E, SE, S, SW, W, NW
vel_x:: .dw 0, VEL_X_DIAG, VEL_X, VEL_X_DIAG, 0, -VEL_X_DIAG, -VEL_X, -VEL_X_DIAG
vel_y:: .dw -VEL_Y, -VEL_Y_DIAG, 0, VEL_Y_DIAG, VEL_Y, VEL_Y_DIAG, 0, -VEL_Y_DIAG

;; Quadrant directions, indexed by sign_y * 2 + sign_x
diag_dir: .db 3, 5, 1, 7

_main::
    call fwk_project_init
    call fwk_video_init
    ld hl, #game_palette
    ld de, #PALETTE_SIZE
    call cpct_setPalette_asm
    ld a, #GRASS_BYTE
    call fwk_video_clear_visible

    cpctm_screenPtr_asm de, VMEM, TRACK_X, TRACK_Y
    ld bc, #(TRACK_H * 256 + TRACK_W)
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    cpctm_screenPtr_asm de, VMEM, INFIELD_X, INFIELD_Y
    ld bc, #(INFIELD_H * 256 + INFIELD_W)
    ld a, #GRASS_BYTE
    call cpct_drawSolidBox_asm

loop:
    call fwk_system_wait_frame
    call car_draw                ;; first, while the beam is in vertical blanking
    call car_drive
    call car_move
    jr loop

;; Erase the car at its drawn position and draw it at the current one. The
;; sprites are opaque and the car never leaves the asphalt.
;; Modified: AF,BC,DE,HL
car_draw:
    ld hl, (prev_x)              ;; L = x, H = y
    call car_ptr
    ld a, #ASPHALT_BYTE
    call cpct_drawSolidBox_asm
    ld a, (car_x)
    ld l, a
    ld a, (car_y)
    ld h, a
    ld (prev_x), hl
    call car_ptr
    ld a, (car_dir)
    ld (drawn_dir), a
    ld l, a
    ld h, #0
    add hl, hl                   ;; * 64, the bytes of a sprite (CAR_W * CAR_H)
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    push de
    ld de, #game_car_sprites
    add hl, de
    pop de
    jp cpct_drawSprite_asm

;; In: L = x, H = y. Out: DE = screen address, B = height, C = width.
;; Modified: AF,BC,DE,HL
car_ptr:
    ld c, l
    ld l, h
    ld h, #0
    call fwk_video_get_ptr
    ex de, hl
    ld bc, #(CAR_H * 256 + CAR_W)
    ret

;; Steer towards the current waypoint and set the speed (lift and coast).
;; Modified: AF,BC,DE,HL
car_drive:
    ld a, (wp_idx)
    ld hl, #wp_x
    call table_get
    ld hl, #car_x
    call axis_distance
    ld (ax), a
    ld a, c
    ld (sign_x), a
    ld a, (wp_idx)
    ld hl, #wp_y
    call table_get
    ld hl, #car_y
    call axis_distance
    ld (ay), a
    ld a, c
    ld (sign_y), a

    ;; Distance in lines, 4*|dx| + |dy|, saturated at DIST_MAX
    ld a, (ax)
    add a, a
    jr c, _cd_far
    add a, a
    jr c, _cd_far
    ld b, a
    ld a, (ay)
    add a, b
    jr nc, _cd_dist
_cd_far:
    ld a, #DIST_MAX
_cd_dist:
    cp #TURN_DIST
    jr nc, _cd_speed
    ld a, (wp_idx)
    inc a
    cp #WP_COUNT
    jr c, _cd_store_wp
    xor a
_cd_store_wp:
    ld (wp_idx), a
    ret                          ;; same course this frame, new target next one

_cd_speed:
    cp #LIFT_DIST
    ld hl, #car_speed
    ld a, (hl)
    jr c, _cd_lift
    cp #MAX_SPEED
    jr nc, _cd_steer
    inc (hl)
    jr _cd_steer
_cd_lift:
    cp #(MIN_SPEED + 1)
    jr c, _cd_steer
    dec (hl)

_cd_steer:
    call wanted_dir
    ld hl, #car_dir
    sub (hl)
    and #DIR_MASK                       ;; eighths of a turn clockwise
    ret z
    cp #DIR_LEFT_FROM
    ld a, (hl)
    jr c, _cd_right
    sub #2
_cd_right:
    inc a
    and #DIR_MASK
    ld (hl), a
    ret

;; Out: A = direction (0..7) closest to the target. Modified: AF,BC,DE,HL
;; An axis wins alone when it is at least twice the other one, both in lines (a
;; byte is 4 lines wide): x when 4*ax >= 2*ay, y when ay >= 8*ax. Reduced to
;; 2*ax >= ay and ay/8 >= ax, exact in 8 bits for any distance.
wanted_dir:
    ld a, (ax)
    ld b, a
    ld a, (ay)
    ld c, a
    ld a, b
    add a, a
    jr c, _wd_x                  ;; 2*ax > 255 >= ay
    cp c
    jr c, _wd_not_x
_wd_x:
    ld a, (sign_x)               ;; E = 2, W = 6
    add a, a
    add a, a
    add a, #DIR_EAST
    ret
_wd_not_x:
    ld a, c
    srl a
    srl a
    srl a
    cp b
    jr c, _wd_diag
    ld a, (sign_y)               ;; S = 4, N = 0
    xor #1
    add a, a
    add a, a
    ret
_wd_diag:
    ld a, (sign_y)
    add a, a
    ld hl, #sign_x
    add a, (hl)
    ld hl, #diag_dir
;; In: HL = table, A = index. Out: A = entry. Modified: F,DE,HL
table_get:
    ld e, a
    ld d, #0
    add hl, de
    ld a, (hl)
    ret

;; In: A = target, HL -> position. Out: A = |target - position|,
;; C = 1 when the target is the smaller one. Unsigned, so any distance is valid.
axis_distance:
    ld c, #0
    sub (hl)
    ret nc
    neg
    inc c
    ret

;; Move car_speed steps along car_dir; car_speed must not be 0 (MIN_SPEED >= 1). Modified: AF,BC,DE,HL
car_move:
    ld hl, #vel_x
    ld de, #car_x_frac
    call axis_move
    ld hl, #vel_y
    ld de, #car_y_frac
;; In: HL = velocity table, DE -> 8.8 position. Modified: AF,BC,DE,HL
axis_move:
    push de
    ld a, (car_dir)
    add a, a
    ld e, a
    ld d, #0
    add hl, de
    ld c, (hl)
    inc hl
    ld b, (hl)                   ;; BC = velocity
    pop hl
    ld e, (hl)
    inc hl
    ld d, (hl)                   ;; DE = position, HL -> its high byte
    ex de, hl
    ld a, (car_speed)
_am_step:
    add hl, bc
    dec a
    jr nz, _am_step
    ex de, hl
    ld (hl), d
    dec hl
    ld (hl), e
    ret
