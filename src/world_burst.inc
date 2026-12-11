; Kill-only producer pass, after the corpse and projectile have been rendered.
; Borrow eight dead-actor cache slots, never add permanent world vertices/RAM.
; screen_x/y arrays temporarily hold Q4 camera coordinates for these vertices.
.import kill_feedback_size
.importzp frame_feedback
.export draw_world_burst,draw_burst_geometry
.export burst_vertex_base,burst_phase,burst_vertex_count,burst_center_height
burst_vertex_base=s_candidate_x
burst_phase=s_candidate_x+1
burst_vertex_count=s_candidate_z
burst_center_height=s_candidate_z+1

.segment "CODE"
.proc draw_world_burst
    lda kill_feedback_size
    and #1
    bne second
    lda door_open
    bne first_main_visible
    lda portal_side
    cmp #2
    jeq done
first_main_visible:
.if ::MISSION_ID = 2
    lda side_door_open
    bne first_visible
    lda portal_side
    cmp #4
    jne done
first_visible:
.elseif ::MISSION_ID = 3
    ; Mission04's first guard lives in the relay, outside the entry airlock.
    lda side_door_open
    bne first_visible
    lda portal_side
    cmp #4
    jeq done
first_visible:
.endif
    lda scene_figure_draw
    jeq done
    lda actor_pose
    cmp #5
    jne done
    ldx #0
    lda #SCENE_FIGURE_POINT
    sta s_point
    lda #SCENE_FIGURE_VERTEX
    sta burst_vertex_base
    lda #28
    bne selected
second:
    lda door_open
    bne second_visible
    lda portal_side
    cmp #2
    jne done
second_visible:
    lda scene_figure2_draw
    jeq done
    lda actor2_pose
    cmp #5
    jne done
    ldx #4
    lda #SCENE_FIGURE2_POINT
    sta s_point
    lda #SCENE_FIGURE2_VERTEX
    sta burst_vertex_base
    lda #36
selected:
    sta burst_center_height
    ; Root transforms are certified by the selected corpse's conservative
    ; render flag (18.25-unit support, larger than the12-unit burst).
    sec
    lda scene_actor_x_q4,x
    sbc s_camera_x
    sta s_dx
    lda scene_actor_x_q4+1,x
    sbc s_camera_x+1
    sta s_dx+1
    sec
    lda scene_actor_z_q4,x
    sbc s_camera_z
    sta s_dz
    lda scene_actor_z_q4+1,x
    sbc s_camera_z+1
    sta s_dz+1
    ldx s_point
    lda scene_point_camera_z_hi,x
    jmi done
    bne front
    lda scene_point_camera_z_lo,x
    cmp #64
    jcc done
front:
    lda #0
    sta burst_phase
    lda #4
    sta burst_vertex_count
    lda frame_feedback
    cmp #4
    beq phase_ready
    lda #4
    sta burst_phase
    lda #8
    sta burst_vertex_count
phase_ready:
::draw_burst_geometry:
.if ::MISSION_ID = 0
    ; Mission01's rack cache is hashed, so invalidate its tags as a whole.
    ldx #OCCLUSION_CACHE_SLOTS-1
    lda #$ff
:
    sta o_cache_tags,x
    dex
    bpl :-
.elseif ::MISSION_ID >= 2
    ; Mission03 hashes (vertex, aperture) cone distances separately.
    ldx #PORTAL_CACHE_SLOTS-1
    lda #0
:
    sta portal_cone_valid,x
    dex
    bpl :-
.endif
    lda burst_vertex_base
    sta s_vertex
    lda #0
    sta s_ticks
vertex:
    ldx s_vertex
    lda #0
    sta portal_valid,x
.if ::MISSION_ID = 1
    sta o_valid_low,x
    sta o_valid_high,x
.endif
    ; Force the existing address helper to return without building a corpse
    ; coordinate. The six bytes below replace that cached coordinate fully.
    lda #1
    sta o_world_valid,x
    stx o_vertex
    jsr oc_world_vertex
    lda s_ticks
    clc
    adc burst_phase
    tax
    lda burst_offset_lo,x
    sta s_local_offset
    lda burst_offset_hi,x
    sta s_local_offset+1
    lda frame_feedback
    cmp #6
    bcc normal_height
    jsr spark_vertex_offsets
    jmp height_ready
normal_height:
    lda burst_height,x
    clc
    adc burst_center_height
    sta m_value
    lda #0
    sta m_value+1
    .repeat 4
        asl m_value
        rol m_value+1
    .endrepeat
height_ready:
    sec
    lda m_value
    sbc s_camera_y
    sta m_value
    lda m_value+1
    sbc s_camera_y+1
    sta m_value+1
    ldy #2
    lda m_value
    sta (o_world_ptr),y
    iny
    lda m_value+1
    sta (o_world_ptr),y
    ; Projection's Y increases down, opposite to world Y.
    jsr negate_value
    ldx s_vertex
    lda m_value
    sta scene_vertex_screen_y_lo,x
    lda m_value+1
    sta scene_vertex_screen_y_hi,x
    lda frame_feedback
    cmp #6
    bcc billboard_position
    jsr spark_vertex_position
    jmp position_ready
billboard_position:
    ldy s_point
    clc
    lda scene_point_camera_x_lo,y
    adc s_local_offset
    sta scene_vertex_screen_x_lo,x
    lda scene_point_camera_x_hi,y
    adc s_local_offset+1
    sta scene_vertex_screen_x_hi,x
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda s_cos
    sta m_coeff
    lda s_cos+1
    sta m_coeff+1
    jsr multiply_q12
    ldy #0
    clc
    lda s_dx
    adc m_value
    sta (o_world_ptr),y
    iny
    lda s_dx+1
    adc m_value+1
    sta (o_world_ptr),y
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda s_sin
    sta m_coeff
    lda s_sin+1
    sta m_coeff+1
    jsr multiply_q12
    ldy #4
    sec
    lda s_dz
    sbc m_value
    sta (o_world_ptr),y
    iny
    lda s_dz+1
    sbc m_value+1
    sta (o_world_ptr),y
position_ready:
    inc s_vertex
    inc s_ticks
    lda s_ticks
    cmp burst_vertex_count
    jne vertex
    lda #0
    sta s_ticks
edge:
    lda s_ticks
    clc
    adc burst_phase
    tax
    lda burst_edges_a,x
    clc
    adc burst_vertex_base
    sta s_ea
    lda burst_edges_b,x
    clc
    adc burst_vertex_base
    sta s_eb
    lda #$fe
    ldx frame_feedback
    cpx #6
    bcc :+
    lda #$fd
:
    sta scene_edge_index
    ; Exact portal clipping: never use whole-actor/whole-cell shortcuts for
    ; the borrowed vertices. Returned intervals remain in original-edge space.
    jsr portal_clip_edge
    lda portal_result
    cmp #1
    beq next
.if ::MISSION_ID < 2
    lda #0
    sta o_result
    lda scene_occlusion_active
    beq visible
    jsr occlusion_clip_edge
    lda o_result
    cmp #1
    beq next
visible:
.endif
    jsr load_burst_camera
    lda portal_result
.if ::MISSION_ID < 2
    ora o_result
.endif
    bne partial
.if ::MISSION_ID < 2
    lda #0
    sta o_snap_mask
.endif
    jsr oc_draw_camera
    jmp next
partial:
    jsr visibility_draw_explicit
next:
    inc s_ticks
    lda s_ticks
    cmp #4
    jne edge
done:
    rts
.endproc

.segment "BANKCODE"
.proc load_burst_camera
    ldx s_ea
    lda scene_vertex_screen_x_lo,x
    sta s_x1
    lda scene_vertex_screen_x_hi,x
    sta s_x1+1
    lda scene_vertex_screen_y_lo,x
    sta s_y1
    lda scene_vertex_screen_y_hi,x
    sta s_y1+1
    ldx s_eb
    lda scene_vertex_screen_x_lo,x
    sta s_x2
    lda scene_vertex_screen_x_hi,x
    sta s_x2+1
    lda scene_vertex_screen_y_lo,x
    sta s_y2
    lda scene_vertex_screen_y_hi,x
    sta s_y2+1
    lda frame_feedback
    cmp #6
    bcc billboard_depth
    jmp spark_load_depth    ; X still identifies the second endpoint.
billboard_depth:
    ldx s_point
    lda scene_point_camera_z_lo,x
    sta s_z1
    sta s_z2
    lda scene_point_camera_z_hi,x
    sta s_z1+1
    sta s_z2+1
    rts
.endproc

; Diamond then four outward fragments. Radius is in world units, so both
; dimensions and location follow the current camera rather than the HUD.
burst_offset_lo: .byte <(0*16),<(8*16),<(0*16),<(-8*16), <(-6*16),<(-12*16),<(6*16),<(12*16),<(-6*16),<(-12*16),<(6*16),<(12*16), <(0*16),<(-2*16),<(2*16),<(-2*16),<(2*16),0,0,0, <(-1*16),<(-3*16),<(1*16),<(3*16),<(-1*16),<(-3*16),<(1*16),<(3*16)
burst_offset_hi: .byte >(0*16),>(8*16),>(0*16),>(-8*16), >(-6*16),>(-12*16),>(6*16),>(12*16),>(-6*16),>(-12*16),>(6*16),>(12*16), >(0*16),>(-2*16),>(2*16),>(-2*16),>(2*16),0,0,0, >(-1*16),>(-3*16),>(1*16),>(3*16),>(-1*16),>(-3*16),>(1*16),>(3*16)
burst_height: .byte 8,0,248,0, 6,12,250,244,250,244,6,12, 0,2,254,254,2,0,0,0, 1,3,255,253,255,253,1,3
; Spark phase 12 is center + four tips, in the original ray order. The three
; unused position entries retain phase 20's offset and the death tables above.
burst_edges_a: .byte 0,1,2,3, 0,2,4,6, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,2,4,6
burst_edges_b: .byte 1,2,3,0, 1,3,5,7, 0,0,0,0, 1,2,3,4, 0,0,0,0, 1,3,5,7
