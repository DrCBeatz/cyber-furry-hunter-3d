; Intersect the up to three portal-visible source intervals with the complement
; of the box's one hidden interval. Interpolate only the final kept fragments
; from the original camera-space endpoints; clipping stages never accumulate
; projection rounding. Called only for a partially portal-clipped source edge.
.segment "BSS"
v_camera: .res 12
v_output: .res 12
v_box_result: .res 1
v_box_lo: .res 2
v_box_hi: .res 2
v_box_lo_plane: .res 1
v_box_hi_plane: .res 1
v_start_plane: .res 1
v_end_plane: .res 1
v_index: .res 1
v_lo: .res 2
v_hi: .res 2
v_axis: .res 1
v_endpoint: .res 1
v_actor_room: .res 2
v_cell_mask: .res 1
v_eye_in_door: .res 1

.segment "BANKCODE"
; Whole-figure containment is a conservative test, independent of movement
; legality. The maximum world X/Z displacement never exceeds local offset:
; seven units for neutral/walk/windup, eighteen for the strike or floor pose.
; Remote-body shortcuts also require the complete body inside the doorway's
; X/Y slabs. The raised fox's ears reach Y50, so remote views of that actor
; keep exact vertical clipping against the doorway lintel.
.proc visibility_prepare
    lda #0
    sta v_actor_room
    sta v_actor_room+1
    sta v_eye_in_door
    ldx portal_side
    lda cell_bits,x
    sta v_cell_mask
    ; A first-room/corridor eye in the doorway X slab sees the whole hall.
    ; From the raised room, only hall edges wholly above the step have a
    ; straight sightline through the open aperture. Bit8 marks those edges.
    lda s_camera_x+1
    cmp #>(64*16)
    bcc actors
    cmp #>(96*16)
    bcc aligned
    bne actors
    lda s_camera_x
    bne actors
aligned:
    lda #1
    sta v_eye_in_door
    lda portal_side
    cmp #2
    beq raised_room
include_hall:
    lda v_cell_mask
    ora #2
    sta v_cell_mask
    bne actors
raised_room:
    lda door_open
    beq actors
    lda v_cell_mask
    ora #SCENE_UPPER_CORRIDOR_MASK
    sta v_cell_mask
actors:
    ldx #0
    ldy #0
    lda actor_pose
    cmp #4
    bcc first
    iny
first:
    jsr room_bounds
    lda #0
    rol
    sta v_actor_room
    ldx #4
    ldy #2
    lda actor2_pose
    cmp #4
    bcc second
    iny
second:
    jsr room_bounds
    lda #0
    rol
    sta v_actor_room+1
    rts
room_bounds:
    lda scene_actor_x_q4+1,x
    cmp min_x_hi,y
    jcc outside
    bne maximum_x
    lda scene_actor_x_q4,x
    cmp min_x_lo,y
    jcc outside
maximum_x:
    lda scene_actor_x_q4+1,x
    cmp max_x_hi,y
    bcc minimum_z
    jne outside
    lda scene_actor_x_q4,x
    cmp max_x_lo,y
    bcc minimum_z
    jne outside
minimum_z:
    lda scene_actor_z_q4+1,x
    cmp min_z_hi,y
    jcc outside
    bne maximum_z
    lda scene_actor_z_q4,x
    cmp min_z_lo,y
    jcc outside
maximum_z:
    lda scene_actor_z_q4+1,x
    cmp max_z_hi,y
    bcc room_inside
    bne outside
    lda scene_actor_z_q4,x
    cmp max_z_lo,y
    bcc room_inside
    bne outside
room_inside:
    ; AABB containment for either room's chamfer: X+Z+2*radius<=288/368.
    ; Conservative support covers every billboard rotation, including the
    ; long strike arm. Keep full Q4 root precision at the chamfer boundary.
    clc
    lda scene_actor_x_q4,x
    adc scene_actor_z_q4,x
    sta m_value
    lda scene_actor_x_q4+1,x
    adc scene_actor_z_q4+1,x
    cmp diagonal_max_hi,y
    bcc cell_visibility
    bne outside
    lda m_value
    cmp diagonal_max_lo,y
    bcc cell_visibility
    bne outside
cell_visibility:
    lda v_cell_mask
    and actor_room_bits,y
    bne inside
    lda v_eye_in_door
    beq outside
    lda door_open
    bne open_path
    lda portal_side
    cmp #2
    beq outside
    cpy #2
    bcs outside
open_path:
    cpy #2
    bcs outside                 ; Raised fox uses exact doorway clipping.
; A neutral body fits the aligned opening only within X71..89.
aperture_width:
    tya
    and #1
    bne outside             ;36-unit strike bounds cannot fit the32-wide opening.
    lda scene_actor_x_q4+1,x
    cmp #>(71*16)
    bcc outside
    bne corridor_max
    lda scene_actor_x_q4,x
    cmp #<(71*16)
    bcc outside
corridor_max:
    lda scene_actor_x_q4+1,x
    cmp #>(89*16)
    bcc inside
    bne outside
    lda scene_actor_x_q4,x
    cmp #<(89*16)
    bcc inside
    bne outside
inside:
    sec
    rts
outside:
    clc
    rts
cell_bits: .byte 1,2,4
actor_room_bits: .byte 1,1,4,4
min_x_lo: .byte <(23*16),<(34*16),<(55*16),<(66*16)
min_x_hi: .byte >(23*16),>(34*16),>(55*16),>(66*16)
max_x_lo: .byte <(169*16),<(158*16),<(137*16),<(126*16)
max_x_hi: .byte >(169*16),>(158*16),>(137*16),>(126*16)
min_z_lo: .byte <(23*16),<(34*16),<(183*16),<(194*16)
min_z_hi: .byte >(23*16),>(34*16),>(183*16),>(194*16)
max_z_lo: .byte <(121*16),<(110*16),<(233*16),<(222*16)
max_z_hi: .byte >(121*16),>(110*16),>(233*16),>(222*16)
diagonal_max_lo: .byte <(274*16),<(252*16),<(354*16),<(332*16)
diagonal_max_hi: .byte >(274*16),>(252*16),>(354*16),>(332*16)
.endproc

; A convex cell contains the whole sightline between any two of its points.
; Static metadata therefore bypasses the portal math for an edge wholly in
; the camera's cell. Dynamic limbs always use the exact runtime kernel.
.proc portal_check_edge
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
    jmp portal_clip_edge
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
    lda o_result
    sta v_box_result
    lda o_lo_plane
    sta v_box_lo_plane
    lda o_hi_plane
    sta v_box_hi_plane
    .repeat 2,I
        lda o_lo+I
        sta v_box_lo+I
        lda o_hi+I
        sta v_box_hi+I
    .endrepeat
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
    lda v_box_result
    bne cut_left
    jsr draw_range
    jmp next
cut_left:
    ; Keep [portal_lo, min(portal_hi, box_lo)].
    lda v_box_lo+1
    cmp v_hi+1
    bcc left_limit
    bne left_ready
    lda v_box_lo
    cmp v_hi
    bcs left_ready
left_limit:
    lda v_box_lo_plane
    sta v_end_plane
    lda v_box_lo
    sta v_hi
    lda v_box_lo+1
    sta v_hi+1
left_ready:
    jsr draw_range
    jsr load_interval
    ; Keep [max(portal_lo, box_hi), portal_hi].
    lda v_box_hi+1
    cmp v_lo+1
    bcc right_ready
    bne right_limit
    lda v_box_hi
    cmp v_lo
    bcc right_ready
    beq right_ready
right_limit:
    lda v_box_hi_plane
    sta v_start_plane
    lda v_box_hi
    sta v_lo
    lda v_box_hi+1
    sta v_lo+1
right_ready:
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
    lda #$ff
    sta v_start_plane
    sta v_end_plane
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
    ; One fraction belongs to all three coordinates of this endpoint.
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
    ora o_ratio
    beq original_first
    lda o_ratio
    and o_ratio+1
    cmp #$ff
    beq original_second
    lda #0
    sta v_axis
axis:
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
    jmp next_endpoint
original_first:
    ldx #0
    beq copy_original
original_second:
    ldx #6
copy_original:
    ; Exact t=0/1 endpoints need no subtract/interpolate/add reconstruction.
    ; Retain the later near-plane, snap and screen-clipping path unchanged.
    ldy v_endpoint
    lda #6
    sta v_axis
copy_byte:
    lda v_camera,x
    sta v_output,y
    inx
    iny
    dec v_axis
    bne copy_byte
next_endpoint:
    lda v_endpoint
    bne draw
    lda #6
    sta v_endpoint
    jmp endpoint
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
    lda #0
    sta o_snap_mask
    ldx v_start_plane
    ldy #0
    jsr box_snap_endpoint
    ldx v_end_plane
    ldy #2
    jsr box_snap_endpoint
    jsr oc_draw_camera
    rts
.endproc

visibility_draw_explicit = visibility_draw_fragments::explicit
.export visibility_draw_explicit
