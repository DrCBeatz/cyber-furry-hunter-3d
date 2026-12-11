; Draw the up to five portal-visible source intervals. Interpolate the fragments
; from the original camera-space endpoints; clipping stages never accumulate
; projection rounding. Called only for a partially portal-clipped source edge.
.segment "BSS"
v_camera: .res 12
v_output: .res 12
v_index: .res 1
v_lo: .res 2
v_hi: .res 2
v_axis: .res 1
v_endpoint: .res 1
v_actor_room: .res 2
v_cell_mask: .res 1
v_eye_in_door: .res 1

.segment "BANKCODE"
; Static whole-cell certificates bypass exact portal clipping only when
; convexity and the complete hallway opening guarantee the whole sightline.
; Dynamic actors retain exact mixed-axis clipping for every limb.
.proc visibility_prepare
    ; Begin with the camera's own convex cell, then add only aligned hall
    ; certificates. No whole-actor shortcut is assumed across the branch.
    lda #0
    sta v_actor_room
    sta v_actor_room+1
    sta v_eye_in_door
    ldx portal_side
    lda cell_bits,x
    sta v_cell_mask
    ; A straight sightline stays in a hallway slab when the eye and the
    ; whole edge are both within its lateral and vertical opening bounds.
    ; Only the three cells of the corresponding branch qualify.
    cpx #3
    bcs side_branch
    lda s_camera_x+1
    cmp #4
    bcc done
    cmp #6
    bcc z_aligned
    bne done
    lda s_camera_x
    bne done
z_aligned:
    cpx #2
    beq raised
    lda v_cell_mask
    ora #2
    sta v_cell_mask
    jmp done
raised:
    lda door_open
    beq done
    lda v_cell_mask
    ora #SCENE_UPPER_CORRIDOR_MASK
    sta v_cell_mask
    rts
side_branch:
    cpx #4
    bne side_hall_access
    lda side_door_open
    beq done
side_hall_access:
    ldx #3                 ; first-room fallthrough must terminate on failure
    lda s_camera_z+1
    cmp #4
    bcc done
    cmp #6
    bcc x_aligned
    bne done
    lda s_camera_z
    bne done
x_aligned:
    lda v_cell_mask
    ora #8
    sta v_cell_mask
    rts
done:
    ; Cell0 can also see the complete eastern hall from its Z64..96 slab.
    cpx #0
    beq side_branch
    rts
cell_bits: .byte 1,2,4,8,16
.endproc

; A convex cell contains the whole sightline between any two of its points.
; Static metadata therefore bypasses the portal math for an edge wholly in
; the camera's cell. Dynamic limbs always use the exact runtime kernel.
.proc portal_check_edge
    ; The relay guard belongs outside the eastern airlock. Suppress its
    ; extended limbs only when the closed panel separates the entry eye.
    lda side_door_open
    bne old_door
    lda portal_side
    cmp #4
    bne old_door
    ldx scene_edge_index
    cpx #SCENE_FIGURE_EDGE
    bcc old_door
    cpx #SCENE_FIGURE_EDGE_END
    jcc gate_hidden
old_door:
    lda door_open
    bne shortcuts
    ; Body ownership defeats purely graphical strike limbs poking through
    ; the closed panel. Generic portal_clip_edge remains a geometry kernel.
    ldx scene_edge_index
    lda portal_side
    cmp #2
    beq far_view
    cpx #SCENE_FIGURE2_EDGE
    bcc shortcuts
    cpx #SCENE_FIGURE2_EDGE_END
    bcc gate_hidden
    bcs shortcuts
far_view:
    cpx #SCENE_FIGURE_EDGE
    bcc shortcuts
    cpx #SCENE_FIGURE_EDGE_END
    bcc gate_hidden
shortcuts:
    lda v_cell_mask
    ldx scene_edge_index
    and scene_portal_cell_mask,x
    bne whole
    cpx #SCENE_FIGURE_EDGE
    bcc raw
    cpx #SCENE_FIGURE_EDGE_END
    bcs second
    lda v_actor_room
    beq raw
    bne whole
second:
    cpx #SCENE_FIGURE2_EDGE
    bcc raw
    cpx #SCENE_FIGURE2_EDGE_END
    bcs raw
    lda v_actor_room+1
    beq raw
whole:
    lda #0
    sta portal_result
    sta portal_lo
    sta portal_lo+1
    lda #1
    sta portal_count
    lda #$ff
    sta portal_hi
    sta portal_hi+1
    rts
raw:
    jmp portal_clip_edge_owned
gate_hidden:
    lda #0
    sta portal_count
    lda #1
    sta portal_result
    rts
.endproc

.proc visibility_draw_fragments
    jsr load_camera_edge
explicit:
    .repeat 2,I
        lda s_x1+I
        sta v_camera+I
        lda s_y1+I
        sta v_camera+2+I
        lda s_z1+I
        sta v_camera+4+I
        lda s_x2+I
        sta v_camera+6+I
        lda s_y2+I
        sta v_camera+8+I
        lda s_z2+I
        sta v_camera+10+I
    .endrepeat
    lda #0
    sta v_index
interval:
    jsr load_interval
    jsr draw_range
next:
    inc v_index
    inc v_index
    lda portal_count
    asl
    cmp v_index
    jne interval
    rts
load_interval:
    ldx v_index
    lda portal_lo,x
    sta v_lo
    lda portal_lo+1,x
    sta v_lo+1
    lda portal_hi,x
    sta v_hi
    lda portal_hi+1,x
    sta v_hi+1
    rts
draw_range:
    lda v_lo+1
    cmp v_hi+1
    bcc nonempty
    bne empty
    lda v_lo
    cmp v_hi
    bcc nonempty
empty:
    rts
nonempty:
    lda #0
    sta v_endpoint
endpoint:
    lda #0
    sta v_axis
axis:
    lda v_endpoint
    beq first_ratio
    lda v_hi
    sta o_ratio
    lda v_hi+1
    jmp ratio_high
first_ratio:
    lda v_lo
    sta o_ratio
    lda v_lo+1
ratio_high:
    sta o_ratio+1
    ldx v_axis
    sec
    lda v_camera+6,x
    sbc v_camera,x
    sta m_value
    lda v_camera+7,x
    sbc v_camera+1,x
    sta m_value+1
    jsr oc_interpolate
    ldx v_axis
    clc
    lda m_value
    adc v_camera,x
    sta o_temp
    lda m_value+1
    adc v_camera+1,x
    sta o_temp+1
    txa
    clc
    adc v_endpoint
    tax
    lda o_temp
    sta v_output,x
    lda o_temp+1
    sta v_output+1,x
    inc v_axis
    inc v_axis
    lda v_axis
    cmp #6
    bne axis
    lda v_endpoint
    bne draw
    lda #6
    sta v_endpoint
    bne endpoint
draw:
    .repeat 2,I
        lda v_output+I
        sta s_x1+I
        lda v_output+2+I
        sta s_y1+I
        lda v_output+4+I
        sta s_z1+I
        lda v_output+6+I
        sta s_x2+I
        lda v_output+8+I
        sta s_y2+I
        lda v_output+10+I
        sta s_z2+I
    .endrepeat
    jsr oc_draw_camera
    rts
.endproc

visibility_draw_explicit = visibility_draw_fragments::explicit
.export visibility_draw_explicit
