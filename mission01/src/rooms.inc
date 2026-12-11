; Conservative room rejection, before scene point transformation/projection.
; Currentcell is always kept. Remote cells must pass doorway/frustum support
; tests; the far room must also have a nonempty path through both openings.
; Retained geometry still uses the exact finite-cell/portal clipping kernel.
; These horizontal aperture tests remain conservative for the raised floor
; and chamfered room: neither enlarges the two unchanged X80..112 openings.
; Vertical aperture and diagonal-wall rejection stay in the exact kernel.
.export scene_visible_rooms,scene_cull_disabled,scene_transformed_points,scene_projected_vertices
.export scene_prepare_rooms
.segment "BSS"
scene_visible_rooms: .res 1
scene_cull_disabled: .res 1      ; Verification fixture only; no player binding.
scene_transformed_points: .res 1
scene_projected_vertices: .res 1
rooms_eye_cell: .res 1
rooms_plane: .res 1
rooms_coeff: .res 8
rooms_dz: .res 2
rooms_sum: .res 4
rooms_span: .res 2
rooms_depth: .res 2

.segment "BANKCODE"
.proc scene_prepare_rooms
    lda scene_cull_disabled
    beq calculate
    lda #7
    sta scene_visible_rooms
    rts
calculate:
    ; Frustum halfspaces before projection:
    ; (sin+cos)*dx +(cos-sin)*dz >=0
    ; (sin-cos)*dx +(cos+sin)*dz >=0.
    clc
    lda s_sin
    adc s_cos
    sta rooms_coeff
    sta rooms_coeff+6
    lda s_sin+1
    adc s_cos+1
    sta rooms_coeff+1
    sta rooms_coeff+7
    sec
    lda s_cos
    sbc s_sin
    sta rooms_coeff+2
    lda s_cos+1
    sbc s_sin+1
    sta rooms_coeff+3
    sec
    lda s_sin
    sbc s_cos
    sta rooms_coeff+4
    lda s_sin+1
    sbc s_cos+1
    sta rooms_coeff+5
    lda s_camera_z+1
    cmp #8
    bcc first_room
    cmp #11
    bcc corridor
    bne last_room
    lda s_camera_z
    beq corridor
last_room:
    lda #2
    sta rooms_eye_cell
    lda #4
    sta scene_visible_rooms
    lda door_open
    jeq filtered
    lda #11
    jsr doorway_visible
    bcc filtered
    lda #6
    sta scene_visible_rooms
    jsr far_room_possible
    bcc filtered
    lda #8
    jsr doorway_visible
    bcc filtered
    lda #7
    sta scene_visible_rooms
    bne filtered
first_room:
    lda #0
    sta rooms_eye_cell
    lda #1
    sta scene_visible_rooms
    lda #8
    jsr doorway_visible
    bcc filtered
    lda #3
    sta scene_visible_rooms
    lda door_open
    beq filtered
    jsr far_room_possible
    bcc filtered
    lda #11
    jsr doorway_visible
    bcc filtered
    lda #7
    sta scene_visible_rooms
    bne filtered
corridor:
    lda #1
    sta rooms_eye_cell
    lda #2
    sta scene_visible_rooms
    lda #8
    jsr doorway_visible
    bcc next_door
    inc scene_visible_rooms
next_door:
    lda door_open
    beq filtered
    lda #11
    jsr doorway_visible
    bcc filtered
    lda scene_visible_rooms
    ora #4
    sta scene_visible_rooms
filtered:
    ; A closed panel hides the entire remote actor, even if an animated
    ; arm's purely graphical bounds could protrude through the gate plane.
    lda door_open
    bne figure_masks
    lda portal_side
    cmp #2
    beq figure_masks
    lda #0
    sta scene_figure2_draw
figure_masks:
    ; Animated arms can protrude into the hall, so keep each figure if
    ; either its room OR the hall survives. Its existing root-frustum test
    ; and exact per-edge portal clipping then decide actual visibility.
    lda scene_visible_rooms
    and #3
    bne second
    sta scene_figure_draw
second:
    lda scene_visible_rooms
    and #6
    bne pickup
    sta scene_figure2_draw
pickup:
    lda scene_visible_rooms
    ; The fixed repair moved to room2; derive its owner from generated data.
    and scene_point_rooms+SCENE_PICKUP_POINT
    bne done
    sta scene_pickup_draw
done:
    rts
.endproc

; Input A=door plane high byte in Q4 (8=z128,11=z176).
; Positive support on both frustum planes is a conservative necessary test.
; A quarter-world-unit margin covers camera transform rounding at screen edges.
.proc doorway_visible
    pha
    sec
    lda #0
    sbc s_camera_z
    sta rooms_dz
    pla
    sbc s_camera_z+1
    sta rooms_dz+1
    lda #0
    sta rooms_plane
plane:
    ldx rooms_plane
    lda rooms_coeff,x
    sta m_coeff
    lda rooms_coeff+1,x
    sta m_coeff+1
    bmi left_end
    lda #7                      ; support corner x112
    bne endpoint
left_end:
    lda #5                      ; support corner x80
endpoint:
    pha
    sec
    lda #0
    sbc s_camera_x
    sta m_value
    pla
    sbc s_camera_x+1
    sta m_value+1
    jsr oc_multiply
    .repeat 4,I
        lda m_product+I
        sta rooms_sum+I
    .endrepeat
    ldx rooms_plane
    lda rooms_coeff+2,x
    sta m_coeff
    lda rooms_coeff+3,x
    sta m_coeff+1
    lda rooms_dz
    sta m_value
    lda rooms_dz+1
    sta m_value+1
    jsr oc_multiply
    clc
    .repeat 4,I
        lda m_product+I
        adc rooms_sum+I
        sta rooms_sum+I
    .endrepeat
    clc
    lda rooms_sum+1
    adc #$40
    lda rooms_sum+2
    adc #0
    lda rooms_sum+3
    adc #0
    bmi outside
    lda rooms_plane
    bne inside
    lda #4
    sta rooms_plane
    jmp plane
inside:
    sec
    rts
outside:
    clc
    rts
.endproc

; Equal32-wide doors,48apart: if eye is h beyond the opening's X slab,
; a through-ray exists only when3*h<=2*distance_to_nearer_door.
; A small conservative allowance retains quantized tangencies.
.proc far_room_possible
    sec
    lda #0
    sbc s_camera_x
    sta rooms_span
    lda #5
    sbc s_camera_x+1
    sta rooms_span+1
    bpl outside_slab
    sec
    lda s_camera_x
    sbc #0
    sta rooms_span
    lda s_camera_x+1
    sbc #7
    sta rooms_span+1
    bmi possible
outside_slab:
    lda rooms_span
    sta rooms_depth
    lda rooms_span+1
    sta rooms_depth+1
    asl rooms_span
    rol rooms_span+1
    clc
    lda rooms_span
    adc rooms_depth
    sta rooms_span
    lda rooms_span+1
    adc rooms_depth+1
    sta rooms_span+1
    lda rooms_eye_cell
    bne last_room
    sec
    lda #0
    sbc s_camera_z
    sta rooms_depth
    lda #8
    sbc s_camera_z+1
    sta rooms_depth+1
    jmp compare
last_room:
    sec
    lda s_camera_z
    sbc #0
    sta rooms_depth
    lda s_camera_z+1
    sbc #11
    sta rooms_depth+1
compare:
    asl rooms_depth
    rol rooms_depth+1
    clc
    lda rooms_depth
    adc #8
    sta rooms_depth
    lda rooms_depth+1
    adc #0
    sta rooms_depth+1
    cmp rooms_span+1
    bcc impossible
    bne possible
    lda rooms_depth
    cmp rooms_span
    bcc impossible
possible:
    sec
    rts
impossible:
    clc
    rts
.endproc
.segment "CODE"
