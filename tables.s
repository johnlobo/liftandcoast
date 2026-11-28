;; Constant tables: starting grid, fuel burn, arcs, push modes, tyres, aero, HUD texts, velocities.
.module game_tables
.include "common.inc"

.area _CODE

;; Starting grid of each car: the player, 0, is the last one (x is counted from the line and the rest set by race_reset): two staggered columns, with the length of a car between each
;; one and the next. The first has its nose on the line, on the inside of the first corner.
;; Cars of a column are 48 lines apart, more than FOLLOW_DIST.
grid::
    CAR GRID_4, 146, LANE_LEFT, 64, 0, 8, 0
    CAR 1, 126, LANE_RIGHT, 64, 1, 0, 0
    CAR GRID_2, 146, LANE_LEFT, 64, 2, 8, 0
    CAR GRID_3, 126, LANE_RIGHT, 64, 3, 4, 1

;; Fuel burned in a frame at each half step of speed, half the square of the speed: going
;; slower saves
burn_rate:: .db 0, 0, 1, 1, 2, 3, 5, 6, 8, 10, 13, 15, 18, 21, 25, 28, 32

;; Distance below which the arc begins, by speed: what the arc advances along the
;; straight, plus the mean delay, half the movement of a frame
turn_dist:: .db 16, 16, 16, 16, 17, 17, 18, 19, 18

box_texts:: .asciz "NO "
    .asciz "YES"
    .asciz "OK "
box_bytes:: .db FUEL_EMPTY_BYTE, FUEL_LOW_BYTE, FUEL_BYTE
push_names:: .asciz "SAVE"
    .asciz "NORM"
    .asciz "PUSH"
;; Top speed, fuel burned in a frame on the throttle and lines it lifts and wear of the
;; tyres in a frame, by push mode
push_table:: .db -4, -1, 32, -1
    .db 0, 0, 12, 0
    .db 12, 2, 0, 1
;; Grip of new tyres (added to the speed of the corners, half to the top speed): S, M, H
tyre_grip:: .db 14, 7, 3
;; Wear in a frame of a corner, S, M, H, a row for each asphalt: smooth, normal, rough
tyre_rate:: .db 5, 2, 1
    .db 7, 2, 1
    .db 10, 5, 2
tyre_bars:: .db 6, 4, 2             ;; of the strategy screen: grip of S, M, H
    .db 2, 4, 6                     ;; and their life
tyre_letters:: .ascii "SMH"          ;; and then those of the aerodynamics: straights, middle, corners
    .ascii "SMC"
;; Top speed and grip in the corners added by each aerodynamics, in sixteenths
aero_table:: .db 5, -5
    .db 0, 0
    .db -5, 5
hud_places:: .asciz "1    2    3    4"
hud_finish:: .asciz "   FINISH    "
hud_press::  .asciz "PRESS ANY KEY"
team_bytes:: .db TEAM_0, TEAM_1, TEAM_2, TEAM_3

;; 8.8 displacement of one speed step, per heading
vel_x::
    .dw 0, VEL_X_1, VEL_X_DIAG, VEL_X_3, VEL_X, VEL_X_3, VEL_X_DIAG, VEL_X_1
    .dw 0, -VEL_X_1, -VEL_X_DIAG, -VEL_X_3, -VEL_X, -VEL_X_3, -VEL_X_DIAG, -VEL_X_1
vel_y::
    .dw -VEL_Y, -VEL_Y_1, -VEL_Y_DIAG, -VEL_Y_3, 0, VEL_Y_3, VEL_Y_DIAG, VEL_Y_1
    .dw VEL_Y, VEL_Y_1, VEL_Y_DIAG, VEL_Y_3, 0, -VEL_Y_3, -VEL_Y_DIAG, -VEL_Y_1

;; Diagonal that corrects the position across a straight, by its direction and
;; whether the target is the smaller coordinate: direction / 2 + sign.
diag_dir:: .db 2, 14, 6, 2, 6, 10, 10, 14
