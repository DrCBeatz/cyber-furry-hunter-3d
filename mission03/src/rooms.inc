; Conservative five-cell rejection before point transformation. A remote
; cell survives only if every opening on its unique tree path touches the
; horizontal view frustum. Exact mixed-axis clipping still decides pixels.
.export scene_visible_rooms,scene_cull_disabled,scene_transformed_points,scene_projected_vertices
.export scene_prepare_rooms
.segment "BSS"
scene_visible_rooms: .res 1
scene_cull_disabled: .res 1
scene_transformed_points: .res 1
scene_projected_vertices: .res 1
rooms_eye_cell: .res 1
rooms_plane: .res 1
rooms_coeff: .res 8
rooms_sum: .res 4
rooms_dx: .res 2
rooms_dz: .res 2
rooms_aperture: .res 1
rooms_apertures_visible: .res 1
rooms_target: .res 1
rooms_path: .res 1

.segment "BANKCODE"
.proc scene_prepare_rooms
    lda scene_cull_disabled
    beq calculate
    lda #31
    sta scene_visible_rooms
    rts
calculate:
    lda portal_side
    sta rooms_eye_cell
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
    lda #0
    sta rooms_apertures_visible
    sta rooms_aperture
opening:
    jsr doorway_visible
    bcc next_opening
    ldx rooms_aperture
    lda portal_bits,x
    ora rooms_apertures_visible
    sta rooms_apertures_visible
next_opening:
    inc rooms_aperture
    lda rooms_aperture
    cmp #4
    bne opening
    lda door_open
    bne doors_ready
    lda rooms_apertures_visible
    and #$fd                 ; locked/closed Z176 opening
    sta rooms_apertures_visible
doors_ready:
    lda side_door_open
    bne both_doors_ready
    lda rooms_apertures_visible
    and #$f7                 ; automatic X176 opening into card room
    sta rooms_apertures_visible
both_doors_ready:
    lda #0
    sta scene_visible_rooms
    sta rooms_target
cell:
    ldx portal_side
    lda portal_root_path,x
    ldx rooms_target
    eor portal_root_path,x
    sta rooms_path
    and rooms_apertures_visible
    cmp rooms_path
    bne next_cell
    lda room_bits,x
    ora scene_visible_rooms
    sta scene_visible_rooms
next_cell:
    inc rooms_target
    lda rooms_target
    cmp #5
    bne cell
    ldx portal_side
    lda scene_visible_rooms
    and portal_potential_cells,x
    sta scene_visible_rooms
    lda side_door_open
    bne first_owner
    lda portal_side
    cmp #4
    bne hide_first_actor
first_owner:
    lda scene_visible_rooms
    and #24                  ; card room plus its adjacent side corridor
    bne second_actor
hide_first_actor:
    lda #0
    sta scene_figure_draw
second_actor:
    lda scene_visible_rooms
    and #6
    bne repair
    sta scene_figure2_draw
repair:
    lda scene_visible_rooms
    and #1
    bne done
    sta scene_pickup_draw
done:
    rts
room_bits: .byte 1,2,4,8,16
.endproc

; Maximize each horizontal frustum halfspace over the finite opening. The
; one-world-unit guard is intentionally generous around rounded camera roots.
.proc doorway_visible
    lda #0
    sta rooms_plane
plane:
    ldx rooms_plane
    ldy rooms_aperture
    cpy #2
    bcs normal_x
    lda rooms_coeff+1,x
    bmi low_x
    lda #6
    bne x_ready
low_x:
    lda #4
    bne x_ready
normal_x:
    lda portal_coordinate_hi,y
x_ready:
    pha
    sec
    lda #0
    sbc s_camera_x
    sta rooms_dx
    pla
    sbc s_camera_x+1
    sta rooms_dx+1
    cpy #2
    bcc normal_z
    lda rooms_coeff+3,x
    bmi low_z
    lda #6
    bne z_ready
low_z:
    lda #4
    bne z_ready
normal_z:
    lda portal_coordinate_hi,y
z_ready:
    pha
    sec
    lda #0
    sbc s_camera_z
    sta rooms_dz
    pla
    sbc s_camera_z+1
    sta rooms_dz+1
    lda rooms_coeff,x
    sta m_coeff
    lda rooms_coeff+1,x
    sta m_coeff+1
    lda rooms_dx
    sta m_value
    lda rooms_dx+1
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
    bpl next
    cmp #$ff
    bne rejected
    lda rooms_sum+2
    cmp #$ff                 ; allow signed sum >= -65536
    bne rejected
next:
    lda rooms_plane
    bne visible
    lda #4
    sta rooms_plane
    jmp plane
visible:
    sec
    rts
rejected:
    clc
    rts
.endproc
