;; Written by scripts/gen_circuits.py: do not edit.
.module game_circuits
.include "common.inc"

.area _CODE

circuits_count:: .db 5
circuits::
    .dw circuit_0
    .dw circuit_1
    .dw circuit_2
    .dw circuit_3
    .dw circuit_4
circuit_maps::
    .dw circuit_0_map
    .dw circuit_1_map
    .dw circuit_2_map
    .dw circuit_3_map
    .dw circuit_4_map

circuit_0:
    .dw circuit_0_boxes, circuit_0_corners, circuit_0_name, 30000
    .db 12, 5, 8, 40, 1
    .db 20, 60, 29, 35, 42, 48
    .db 8, 19, 19, 59, 59, 70, 70, 8, 0, 0, 0, 0, 0, 0, 0, 0
    .db 5, 22, 22, 56, 56, 73, 73, 5, 0, 0, 0, 0, 0, 0, 0, 0
    .db 2, 25, 25, 53, 53, 76, 76, 2, 0, 0, 0, 0, 0, 0, 0, 0
    .db 24, 24, 85, 85, 24, 24, 126, 126, 0, 0, 0, 0, 0, 0, 0, 0
    .db 14, 14, 75, 75, 14, 14, 136, 136, 0, 0, 0, 0, 0, 0, 0, 0
    .db 4, 4, 65, 65, 4, 4, 146, 146, 0, 0, 0, 0, 0, 0, 0, 0
    .db 0, 4, 8, 4, 0, 4, 8, 12, 0, 0, 0, 0, 0, 0, 0, 0
    .db 10, 12, -10, -12, 10, 12, 10, 12, 0, 0, 0, 0, 0, 0, 0, 0
    .db 64, 48, 32, 32, 48, 64, 80, 80, 0, 0, 0, 0, 0, 0, 0, 0
circuit_0_boxes:
    PANEL_BOX 2, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 19, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 19, 63, 40, 32, ASPHALT_BYTE
    PANEL_BOX 59, 63, 2, 32, ASPHALT_BYTE
    PANEL_BOX 53, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 53, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 70, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 124, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 124, 36, 32, ASPHALT_BYTE
    PANEL_BOX 24, 108, 32, 16, ASPHALT_BYTE
    PANEL_BOX 27, 120, 26, 4, GRASS_BYTE
    PANEL_BOX 28, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 28, 96, 4, 2, TEAM_0
    PANEL_BOX 34, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 34, 96, 4, 2, TEAM_1
    PANEL_BOX 41, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 41, 96, 4, 2, TEAM_2
    PANEL_BOX 47, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 47, 96, 4, 2, TEAM_3
    .db PANEL_END
circuit_0_corners:
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 27, 2, NE
    CORNER_OUTER 19, 95, SW
    CORNER_OUTER 61, 95, SE
    CORNER_OUTER 53, 2, NW
    CORNER_OUTER 78, 2, NE
    CORNER_OUTER 78, 156, SE
    CORNER_OUTER 2, 156, SW
    CORNER_INNER 10, 34, NW
    CORNER_INNER 19, 34, NE
    CORNER_INNER 27, 63, SW
    CORNER_INNER 53, 63, SE
    CORNER_INNER 61, 34, NW
    CORNER_INNER 70, 34, NE
    CORNER_INNER 70, 124, SE
    CORNER_INNER 10, 124, SW
    CORNER 24, 108, NE, RAMP_W, RAMP_H, game_ramp
    CORNER 56, 108, NW, RAMP_W, RAMP_H, game_ramp
    .db TRACK_END
circuit_0_name: .asciz "     LA U    "
circuit_0_map:
    PANEL_BOX 60, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 63, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 63, 31, 7, 3, TEXT_BYTE
    PANEL_BOX 69, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 69, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 72, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 41, 13, 3, TEXT_BYTE
    .db PANEL_END

circuit_1:
    .dw circuit_1_boxes, circuit_1_corners, circuit_1_name, 26500
    .db 12, 5, 10, 40, 2
    .db 20, 60, 29, 35, 42, 48
    .db 8, 19, 19, 42, 42, 53, 53, 70, 70, 8, 0, 0, 0, 0, 0, 0
    .db 5, 22, 22, 39, 39, 56, 56, 73, 73, 5, 0, 0, 0, 0, 0, 0
    .db 2, 25, 25, 36, 36, 59, 59, 76, 76, 2, 0, 0, 0, 0, 0, 0
    .db 24, 24, 85, 85, 24, 24, 85, 85, 126, 126, 0, 0, 0, 0, 0, 0
    .db 14, 14, 75, 75, 14, 14, 75, 75, 136, 136, 0, 0, 0, 0, 0, 0
    .db 4, 4, 65, 65, 4, 4, 65, 65, 146, 146, 0, 0, 0, 0, 0, 0
    .db 0, 4, 8, 4, 0, 4, 8, 4, 8, 12, 0, 0, 0, 0, 0, 0
    .db 10, 12, -10, -12, 10, 12, -10, 12, 10, 12, 0, 0, 0, 0, 0, 0
    .db 64, 48, 32, 32, 48, 48, 32, 48, 64, 80, 0, 0, 0, 0, 0, 0
circuit_1_boxes:
    PANEL_BOX 2, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 19, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 19, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 36, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 36, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 53, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 53, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 70, 63, 8, 93, ASPHALT_BYTE
    PANEL_BOX 2, 124, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 124, 36, 32, ASPHALT_BYTE
    PANEL_BOX 24, 108, 32, 16, ASPHALT_BYTE
    PANEL_BOX 27, 120, 26, 4, GRASS_BYTE
    PANEL_BOX 28, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 28, 96, 4, 2, TEAM_0
    PANEL_BOX 34, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 34, 96, 4, 2, TEAM_1
    PANEL_BOX 41, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 41, 96, 4, 2, TEAM_2
    PANEL_BOX 47, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 47, 96, 4, 2, TEAM_3
    .db PANEL_END
circuit_1_corners:
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 27, 2, NE
    CORNER_OUTER 19, 95, SW
    CORNER_OUTER 44, 95, SE
    CORNER_OUTER 36, 2, NW
    CORNER_OUTER 61, 2, NE
    CORNER_OUTER 53, 95, SW
    CORNER_OUTER 78, 63, NE
    CORNER_OUTER 78, 156, SE
    CORNER_OUTER 2, 156, SW
    CORNER_INNER 10, 34, NW
    CORNER_INNER 19, 34, NE
    CORNER_INNER 27, 63, SW
    CORNER_INNER 36, 63, SE
    CORNER_INNER 44, 34, NW
    CORNER_INNER 53, 34, NE
    CORNER_INNER 61, 63, SW
    CORNER_INNER 70, 95, NE
    CORNER_INNER 70, 124, SE
    CORNER_INNER 10, 124, SW
    CORNER 24, 108, NE, RAMP_W, RAMP_H, game_ramp
    CORNER 56, 108, NW, RAMP_W, RAMP_H, game_ramp
    .db TRACK_END
circuit_1_name: .asciz "  SERPIENTE  "
circuit_1_map:
    PANEL_BOX 60, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 63, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 63, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 66, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 66, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 69, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 69, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 72, 31, 1, 13, TEXT_BYTE
    PANEL_BOX 60, 41, 13, 3, TEXT_BYTE
    .db PANEL_END

circuit_2:
    .dw circuit_2_boxes, circuit_2_corners, circuit_2_name, 30900
    .db 12, 6, 4, 40, 0
    .db 20, 60, 29, 35, 42, 48
    .db 8, 70, 70, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 5, 73, 73, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 2, 76, 76, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 24, 24, 126, 126, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 14, 14, 136, 136, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 4, 4, 146, 146, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 0, 4, 8, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 10, 12, 10, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .db 64, 80, 64, 80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
circuit_2_boxes:
    PANEL_BOX 2, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 2, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 2, 36, 32, ASPHALT_BYTE
    PANEL_BOX 70, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 124, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 124, 36, 32, ASPHALT_BYTE
    PANEL_BOX 24, 108, 32, 16, ASPHALT_BYTE
    PANEL_BOX 27, 120, 26, 4, GRASS_BYTE
    PANEL_BOX 28, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 28, 96, 4, 2, TEAM_0
    PANEL_BOX 34, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 34, 96, 4, 2, TEAM_1
    PANEL_BOX 41, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 41, 96, 4, 2, TEAM_2
    PANEL_BOX 47, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 47, 96, 4, 2, TEAM_3
    .db PANEL_END
circuit_2_corners:
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 78, 2, NE
    CORNER_OUTER 78, 156, SE
    CORNER_OUTER 2, 156, SW
    CORNER_INNER 10, 34, NW
    CORNER_INNER 70, 34, NE
    CORNER_INNER 70, 124, SE
    CORNER_INNER 10, 124, SW
    CORNER 24, 108, NE, RAMP_W, RAMP_H, game_ramp
    CORNER 56, 108, NW, RAMP_W, RAMP_H, game_ramp
    .db TRACK_END
circuit_2_name: .asciz "    OVALO    "
circuit_2_map:
    PANEL_BOX 60, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 21, 13, 3, TEXT_BYTE
    PANEL_BOX 72, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 41, 13, 3, TEXT_BYTE
    .db PANEL_END

circuit_3:
    .dw circuit_3_boxes, circuit_3_corners, circuit_3_name, 26100
    .db 12, 5, 10, 48, 2
    .db 31, 66, 39, 44, 50, 55
    .db 25, 8, 8, 36, 36, 59, 59, 70, 70, 25, 0, 0, 0, 0, 0, 0
    .db 22, 5, 5, 39, 39, 56, 56, 73, 73, 22, 0, 0, 0, 0, 0, 0
    .db 19, 2, 2, 42, 42, 53, 53, 76, 76, 19, 0, 0, 0, 0, 0, 0
    .db 65, 65, 24, 24, 85, 85, 24, 24, 126, 126, 0, 0, 0, 0, 0, 0
    .db 75, 75, 14, 14, 75, 75, 14, 14, 136, 136, 0, 0, 0, 0, 0, 0
    .db 85, 85, 4, 4, 65, 65, 4, 4, 146, 146, 0, 0, 0, 0, 0, 0
    .db 0, 12, 0, 4, 8, 4, 0, 4, 8, 12, 0, 0, 0, 0, 0, 0
    .db -10, 12, 10, 12, -10, -12, 10, 12, 10, 12, 0, 0, 0, 0, 0, 0
    .db 32, 32, 64, 48, 32, 32, 48, 64, 80, 48, 0, 0, 0, 0, 0, 0
circuit_3_boxes:
    PANEL_BOX 19, 63, 8, 93, ASPHALT_BYTE
    PANEL_BOX 2, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 2, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 2, 2, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 2, 2, 32, ASPHALT_BYTE
    PANEL_BOX 36, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 36, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 53, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 53, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 70, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 19, 124, 40, 32, ASPHALT_BYTE
    PANEL_BOX 59, 124, 19, 32, ASPHALT_BYTE
    PANEL_BOX 35, 108, 27, 16, ASPHALT_BYTE
    PANEL_BOX 38, 120, 21, 4, GRASS_BYTE
    PANEL_BOX 38, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 38, 96, 4, 2, TEAM_0
    PANEL_BOX 43, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 43, 96, 4, 2, TEAM_1
    PANEL_BOX 49, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 49, 96, 4, 2, TEAM_2
    PANEL_BOX 54, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 54, 96, 4, 2, TEAM_3
    .db PANEL_END
circuit_3_corners:
    CORNER_OUTER 27, 63, NE
    CORNER_OUTER 2, 95, SW
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 44, 2, NE
    CORNER_OUTER 36, 95, SW
    CORNER_OUTER 61, 95, SE
    CORNER_OUTER 53, 2, NW
    CORNER_OUTER 78, 2, NE
    CORNER_OUTER 78, 156, SE
    CORNER_OUTER 19, 156, SW
    CORNER_INNER 19, 95, NE
    CORNER_INNER 10, 63, SW
    CORNER_INNER 10, 34, NW
    CORNER_INNER 36, 34, NE
    CORNER_INNER 44, 63, SW
    CORNER_INNER 53, 63, SE
    CORNER_INNER 61, 34, NW
    CORNER_INNER 70, 34, NE
    CORNER_INNER 70, 124, SE
    CORNER_INNER 27, 124, SW
    CORNER 35, 108, NE, RAMP_W, RAMP_H, game_ramp
    CORNER 62, 108, NW, RAMP_W, RAMP_H, game_ramp
    .db TRACK_END
circuit_3_name: .asciz "    ZIGZAG   "
circuit_3_map:
    PANEL_BOX 63, 31, 1, 13, TEXT_BYTE
    PANEL_BOX 60, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 60, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 60, 21, 7, 3, TEXT_BYTE
    PANEL_BOX 66, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 66, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 69, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 69, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 72, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 63, 41, 10, 3, TEXT_BYTE
    .db PANEL_END

circuit_4:
    .dw circuit_4_boxes, circuit_4_corners, circuit_4_name, 26500
    .db 12, 5, 10, 31, 0
    .db 14, 49, 22, 27, 33, 38
    .db 8, 19, 19, 42, 42, 70, 70, 53, 53, 8, 0, 0, 0, 0, 0, 0
    .db 5, 22, 22, 39, 39, 73, 73, 56, 56, 5, 0, 0, 0, 0, 0, 0
    .db 2, 25, 25, 36, 36, 76, 76, 59, 59, 2, 0, 0, 0, 0, 0, 0
    .db 24, 24, 85, 85, 24, 24, 65, 65, 126, 126, 0, 0, 0, 0, 0, 0
    .db 14, 14, 75, 75, 14, 14, 75, 75, 136, 136, 0, 0, 0, 0, 0, 0
    .db 4, 4, 65, 65, 4, 4, 85, 85, 146, 146, 0, 0, 0, 0, 0, 0
    .db 0, 4, 8, 4, 0, 4, 8, 12, 8, 12, 0, 0, 0, 0, 0, 0
    .db 10, 12, -10, -12, 10, 12, 10, -12, 10, 12, 0, 0, 0, 0, 0, 0
    .db 64, 48, 32, 32, 64, 48, 32, 32, 64, 80, 0, 0, 0, 0, 0, 0
circuit_4_boxes:
    PANEL_BOX 2, 2, 8, 154, ASPHALT_BYTE
    PANEL_BOX 2, 2, 25, 32, ASPHALT_BYTE
    PANEL_BOX 19, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 19, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 36, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 36, 2, 40, 32, ASPHALT_BYTE
    PANEL_BOX 76, 2, 2, 32, ASPHALT_BYTE
    PANEL_BOX 70, 2, 8, 93, ASPHALT_BYTE
    PANEL_BOX 53, 63, 25, 32, ASPHALT_BYTE
    PANEL_BOX 53, 63, 8, 93, ASPHALT_BYTE
    PANEL_BOX 2, 124, 40, 32, ASPHALT_BYTE
    PANEL_BOX 42, 124, 19, 32, ASPHALT_BYTE
    PANEL_BOX 18, 108, 27, 16, ASPHALT_BYTE
    PANEL_BOX 21, 120, 21, 4, GRASS_BYTE
    PANEL_BOX 21, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 21, 96, 4, 2, TEAM_0
    PANEL_BOX 26, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 26, 96, 4, 2, TEAM_1
    PANEL_BOX 32, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 32, 96, 4, 2, TEAM_2
    PANEL_BOX 37, 98, 4, 10, ASPHALT_BYTE
    PANEL_BOX 37, 96, 4, 2, TEAM_3
    .db PANEL_END
circuit_4_corners:
    CORNER_OUTER 2, 2, NW
    CORNER_OUTER 27, 2, NE
    CORNER_OUTER 19, 95, SW
    CORNER_OUTER 44, 95, SE
    CORNER_OUTER 36, 2, NW
    CORNER_OUTER 78, 2, NE
    CORNER_OUTER 78, 95, SE
    CORNER_OUTER 53, 63, NW
    CORNER_OUTER 61, 156, SE
    CORNER_OUTER 2, 156, SW
    CORNER_INNER 10, 34, NW
    CORNER_INNER 19, 34, NE
    CORNER_INNER 27, 63, SW
    CORNER_INNER 36, 63, SE
    CORNER_INNER 44, 34, NW
    CORNER_INNER 70, 34, NE
    CORNER_INNER 70, 63, SE
    CORNER_INNER 61, 95, NW
    CORNER_INNER 53, 124, SE
    CORNER_INNER 10, 124, SW
    CORNER 18, 108, NE, RAMP_W, RAMP_H, game_ramp
    CORNER 45, 108, NW, RAMP_W, RAMP_H, game_ramp
    .db TRACK_END
circuit_4_name: .asciz "  HORQUILLAS "
circuit_4_map:
    PANEL_BOX 60, 21, 1, 23, TEXT_BYTE
    PANEL_BOX 60, 21, 4, 3, TEXT_BYTE
    PANEL_BOX 63, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 63, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 66, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 66, 21, 7, 3, TEXT_BYTE
    PANEL_BOX 72, 21, 1, 13, TEXT_BYTE
    PANEL_BOX 69, 31, 4, 3, TEXT_BYTE
    PANEL_BOX 69, 31, 1, 13, TEXT_BYTE
    PANEL_BOX 60, 41, 10, 3, TEXT_BYTE
    .db PANEL_END
