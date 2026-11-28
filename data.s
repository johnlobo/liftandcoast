;; RAM variables: cars, order, state of the race, HUD notes, the circuit being raced.
.module game_data
.include "common.inc"

.area _DATA

cars:: .ds CAR_COUNT * CAR_SIZE  ;; copied from grid at the start of a race
trails:: .ds CAR_COUNT * TRAIL_SIZE ;; of each car: 1 while its trail is on screen, x, y
slow_every:: .db SLOW_EVERY       ;; 0: every frame (the tests)
slow_left:: .db SLOW_EVERY
no_wait:: .db 0                      ;; not 0: do not wait for the screen, to measure races faster
trail_ptr:: .dw 0                 ;; record of the car being looked at
trail_x:: .db 0                   ;; and where its trail goes
trail_y:: .db 0
order:: .ds CAR_COUNT            ;; numbers of the cars from first to last
finished:: .db 0                 ;; cars that have seen the chequered flag
waiting:: .db 0                  ;; WAIT_RELEASE or WAIT_PRESS before a race, 0 in it
race_laps:: .db 0
result_time:: .db 0              ;; frames left of the result, once all have finished
rank_pos:: .db 0                  ;; place compared with the next one in this frame
hud_item:: .db 0                  ;; item of the HUD checked in this frame
hud_lap_text:: .ascii "  LAP "
hud_lap_digits:: .ascii " 1"
    .ascii "/"
hud_laps:: .ascii " 9"
    .asciz "  "
hud_next:: .dw hud_none           ;; next character of the title
hud_next_x:: .db 0
hud_char:: .db 0                  ;; string of one character
hud_none:: .db 0
push_mode:: .db 0                ;; order of the player: PUSH_SAVE, PUSH_NORM, PUSH_PUSH
tyre_choice:: .db TYRE_M          ;; of the player
aero_choice:: .db AERO_M         ;; and its aerodynamics
push_held:: .db 0                 ;; 1 while its key is still down
hud_cell:: .db 0                  ;; cell of the item being drawn
hud_drawn:: .ds HUD_ITEMS        ;; what each one shows, HUD_NONE when nothing

;; The circuit being raced, copied from its tables in circuits.s (generated). One waypoint
;; per corner for each lane: the line of a car driving on the right of the straights, in
;; the middle and on the left. The lines never cross, so cars can go side by side
;; through corners. wp_dir is the direction of the straight that ends at the waypoint.
circuit::
circuit_boxes::   .dw 0           ;; asphalt, pit lane
circuit_corners:: .dw 0
circuit_name::    .dw 0
fuel_start::     .dw 0
circuit_laps::    .db 0
fuel_bar::        .db 0           ;; fuel / 256 of each byte of the bar
wp_count::       .db 0
line_x::         .db 0
asphalt::        .db 0           ;; SMOOTH, NORMAL or ROUGH: how fast tyres wear
pit_x::          .db 0           ;; ends of the pit lane
pit_end::        .db 0
pit_places::     .ds CAR_COUNT   ;; x of the cars in their garages
wp_x::           .ds WP_MAX * 3
wp_y::           .ds WP_MAX * 3
wp_dir::         .ds WP_MAX
lane_length::    .ds WP_MAX      ;; lines a straight is longer by in each lane to the left
corner_speed::   .ds WP_MAX
circuit_number:: .db 0

main_dir:: .db 0                  ;; direction of the straight being driven
along::    .db 0                  ;; |target - position| along it, and 1 in
along_s::  .db 0                  ;; along_s when the target is the smaller one
cross::    .db 0                  ;; the same across it
cross_s::  .db 0
try_lane:: .db 0                  ;; lane being considered for overtaking
follows::  .db 0                  ;; 1 when some car ahead sets the pace
gap_min::  .db 0                  ;; gap below which the car follows
coasting:: .db 0                  ;; 1 while the car of this turn is off the throttle
limit::    .db 0                  ;; top speed for this frame: corner, car very close
clear::    .db 0                  ;; gap another lane needs to be clear
rand::    .db RAND_SEED
pace::     .db 0                  ;; cruising speed for this frame
