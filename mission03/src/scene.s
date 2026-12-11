; Five-cell wireframe mission with perpendicular card and CPU branches.
; Player is unsigned Q8.8; camera coordinates are signed Q12.4.
; Scalar trig is Q12, with shared X/Z transforms for vertices at different heights.
; Projected coordinates retain three fractional bits through viewport clipping.
.setcpu "6502"
.macpack longbranch
.importzp buttons,line_x1,line_y1,line_x2,line_y2,figure_visible,figure_draw,figure2_visible,figure2_draw
.import raster_begin,render_line
.import actor_x,actor_z,actor_pose,actor2_x,actor2_z,actor2_pose,pickup_visible
.import module_count,keycard_count
.export clip_screen
.import door_open,side_door_open,projectile_active,projectile_x,projectile_z
.export boot_chungus,scene_controls,render_scene
.export scene_sin_lo,scene_sin_hi
.exportzp player_x,player_z,yaw,scene_line_count,scene_rejected_count,scene_edge_index
.exportzp scene_box_culled_count,scene_figure_line_count,scene_box_face_mask
.exportzp scene_occlusion_test_count,scene_occlusion_rejected_count,scene_occlusion_split_count,scene_occlusion_plane_count,scene_occlusion_active
.exportzp scene_occlusion_bounds_valid,scene_occlusion_bounds_rejected_count
.export clipped_screen_x1,clipped_screen_y1,clipped_screen_x2,clipped_screen_y2
.export scene_point_camera_x_lo,scene_point_camera_x_hi,scene_point_camera_z_lo,scene_point_camera_z_hi
.export scene_vertex_screen_x_lo,scene_vertex_screen_x_hi,scene_vertex_screen_y_lo,scene_vertex_screen_y_hi,scene_vertex_front
.export scene_projectile_draw,scene_projectile_x_q4,scene_projectile_z_q4
.export scene_actor_x_q4,scene_actor_z_q4,scene_actor2_x_q4,scene_actor2_z_q4,scene_pickup_draw
.export scene_figure2_line_count,scene_figure_draw,scene_figure2_draw
.exportzp s_camera_x,s_camera_z,s_camera_y,s_ea,s_eb
.export o_world,o_world_tail,o_world_valid
.export project_value,emit_clipped_line,negate_value
.exportzp m_value,m_den

.segment "BANKDATA"
.include "../assets/scene.inc"
.include "../assets/scene-tables.inc"
; World coordinates remain cached per vertex for exact portal clipping.
SCENE_WORLD_INTERNAL_COUNT=SCENE_VERTEX_COUNT
.assert SCENE_VERTEX_COUNT <= 128, error, "Packed vertex offsets require fewer than 129 vertices"
.assert SCENE_WORLD_INTERNAL_COUNT*6 <= $600, error, "World cache must fit internal RAM"
.export SCENE_WORLD_INTERNAL_COUNT

.segment "ZEROPAGE"
player_x: .res 2
player_z: .res 2
yaw: .res 1
scene_line_count: .res 1
scene_rejected_count: .res 1
scene_edge_index: .res 1
scene_box_culled_count: .res 1
scene_figure_line_count: .res 1
scene_box_face_mask: .res 1
s_ticks: .res 1
s_turn_phase: .res 1
s_candidate_x: .res 2
s_candidate_z: .res 2
s_move_x: .res 2
s_move_z: .res 2
s_sin: .res 2
s_cos: .res 2
s_camera_x: .res 2
s_camera_z: .res 2
s_camera_y: .res 2
s_dx: .res 2
s_dz: .res 2
s_temp: .res 2
s_point: .res 1
s_vertex: .res 1
s_ea: .res 1
s_eb: .res 1
s_code1: .res 1
s_code2: .res 1
s_clip_count: .res 1
s_boundary: .res 2
m_value: .res 2
m_coeff: .res 2
m_sign: .res 1
m_a: .res 4
m_b: .res 2
m_product: .res 4
m_den: .res 2
m_factor: .res 2
m_count: .res 1
s_z1: .res 2
s_z2: .res 2
s_x1: .res 2
s_x2: .res 2
s_y1: .res 2
s_y2: .res 2
clipped_screen_x1: .res 2
clipped_screen_y1: .res 2
clipped_screen_x2: .res 2
clipped_screen_y2: .res 2
scene_occlusion_test_count: .res 1
scene_occlusion_rejected_count: .res 1
scene_occlusion_split_count: .res 1
scene_occlusion_plane_count: .res 1
scene_occlusion_active: .res 1
scene_occlusion_bounds_valid: .res 1
scene_occlusion_bounds_rejected_count: .res 1
o_ptr: .res 2
o_vertex: .res 1
o_world_ptr: .res 2
o_axis: .res 1
o_num: .res 4
o_den: .res 4
o_ratio: .res 2
o_temp: .res 2
; Last-depth cache and private scratch for bounded reciprocal projection.
; Zero is an invalid cached depth; normal depths are >=64 Q4 units.
rp_depth: .res 2
rp_recip: .res 2
rp_shift: .res 1
rp_norm: .res 2
rp_byte_a: .res 1
rp_byte_b: .res 1
rp_mul: .res 2

.segment "BSS"
scene_point_camera_x_lo: .res SCENE_POINT_COUNT
scene_point_camera_x_hi: .res SCENE_POINT_COUNT
scene_point_camera_z_lo: .res SCENE_POINT_COUNT
scene_point_camera_z_hi: .res SCENE_POINT_COUNT
scene_vertex_screen_x_lo: .res SCENE_VERTEX_COUNT
scene_vertex_screen_x_hi: .res SCENE_VERTEX_COUNT
scene_vertex_screen_y_lo: .res SCENE_VERTEX_COUNT
scene_vertex_screen_y_hi: .res SCENE_VERTEX_COUNT
scene_vertex_front: .res SCENE_VERTEX_COUNT
; One rounded root is shared by projection and world-space occlusion.
scene_projectile_draw: .res 1
scene_projectile_x_q4: .res 2
scene_projectile_z_q4: .res 2
scene_actor_x_q4: .res 2
scene_actor_z_q4: .res 2
scene_actor2_x_q4: .res 2
scene_actor2_z_q4: .res 2
s_pose_offset: .res 1
s_pose2_offset: .res 1
scene_figure2_line_count: .res 1
scene_figure_draw: .res 1
scene_figure2_draw: .res 1
s_local_offset: .res 2
scene_pickup_draw: .res 1

.segment "INTERNAL"
; Camera-relative coordinates are shared by every aperture in this picture.
o_world: .res SCENE_WORLD_INTERNAL_COUNT*6
.segment "BSS"
o_world_tail: .res (SCENE_VERTEX_COUNT-SCENE_WORLD_INTERNAL_COUNT)*6
o_world_valid: .res SCENE_VERTEX_COUNT

.segment "CODE"
.proc boot_chungus
    lda #0
    sta player_x
    sta player_z
    sta yaw
    sta s_turn_phase
    sta scene_cull_disabled
    lda #88
    sta player_x+1
    lda #36
    sta player_z+1
    rts
.endproc

; Move at half a world unit per elapsed refresh. Turning is one of256 angles
; every other refresh. Collision is tested separately for each axis/tick.
.proc scene_controls
    sta s_ticks
    jeq done
next_tick:
    lda s_turn_phase
    eor #1
    sta s_turn_phase
    beq movement
    lda buttons
    and #$80
    bne movement
    lda buttons
    and #2
    beq turn_right
    dec yaw
turn_right:
    lda buttons
    and #1
    beq movement
    inc yaw
movement:
    lda #0
    sta s_move_x
    sta s_move_x+1
    sta s_move_z
    sta s_move_z+1
    lda buttons
    and #8
    beq backward
    ldx yaw
    jsr add_forward
backward:
    lda buttons
    and #4
    beq strafe
    lda yaw
    eor #$80
    tax
    jsr add_forward
strafe:
    lda buttons
    and #$80
    beq move_axes
    lda buttons
    and #2
    beq strafe_right
    lda yaw
    sec
    sbc #64
    tax
    jsr add_forward
strafe_right:
    lda buttons
    and #1
    beq move_axes
    lda yaw
    clc
    adc #64
    tax
    jsr add_forward
move_axes:
    lda player_z
    sta s_candidate_z
    lda player_z+1
    sta s_candidate_z+1
    clc
    lda player_x
    adc s_move_x
    sta s_candidate_x
    lda player_x+1
    adc s_move_x+1
    sta s_candidate_x+1
    jsr position_legal
    bcc blocked_x
    lda s_candidate_x
    sta player_x
    lda s_candidate_x+1
    sta player_x+1
blocked_x:
    lda player_x
    sta s_candidate_x
    lda player_x+1
    sta s_candidate_x+1
    clc
    lda player_z
    adc s_move_z
    sta s_candidate_z
    lda player_z+1
    adc s_move_z+1
    sta s_candidate_z+1
    jsr position_legal
    bcc blocked_z
    lda s_candidate_z
    sta player_z
    lda s_candidate_z+1
    sta player_z+1
blocked_z:
    dec s_ticks
    jne next_tick
done:
    rts
add_forward:
    clc
    lda s_move_x
    adc scene_move_lo,x
    sta s_move_x
    lda s_move_x+1
    adc scene_move_hi,x
    sta s_move_x+1
    txa
    clc
    adc #64
    tax
    clc
    lda s_move_z
    adc scene_move_lo,x
    sta s_move_z
    lda s_move_z+1
    adc scene_move_hi,x
    sta s_move_z+1
    rts
.endproc

; Carry set: centre is inside the inset room/passage union and clear of both
; automatic panels. Axis sliding uses this same full-fraction certificate.
.import door_position_legal,side_door_position_legal
.proc position_legal
    ldx #s_candidate_x
    jsr door_position_legal
    jcc invalid
    ldx #s_candidate_x
    jsr side_door_position_legal
    jcc invalid
    lda s_candidate_x+1
    cmp #180
    jcs card_room
    cmp #124
    bcc old_cells
    lda s_candidate_z+1
    cmp #68
    bcc old_cells
    cmp #92
    jcc valid
    bne old_cells
    lda s_candidate_z
    jeq valid
old_cells:
    lda s_candidate_z+1
    cmp #180
    jcs room2
    lda s_candidate_x+1
    cmp #20
    jcc invalid
    cmp #124
    bcc z_min
    jne invalid
    lda s_candidate_x
    jne invalid
z_min:
    lda s_candidate_z+1
    cmp #20
    jcc invalid
    cmp #124
    jcc storage_chamfer
    bne corridor
    lda s_candidate_z
    jeq storage_chamfer
corridor:
    lda s_candidate_z+1
    cmp #180
    bcc corridor_x
    jne invalid
    lda s_candidate_z
    jne invalid
corridor_x:
    ; Equal-width aligned openings preserve full radius-four jamb clearance.
    lda s_candidate_x+1
    cmp #68
    jcc invalid
    cmp #92
    jcc valid
    jne invalid
    lda s_candidate_x
    jne invalid
    jmp valid
card_room:
    lda s_candidate_x+1
    cmp #236
    bcc card_depth
    jne invalid
    lda s_candidate_x
    jne invalid
card_depth:
    lda s_candidate_z+1
    cmp #52
    jcc invalid
    cmp #108
    jcc valid
    jne invalid
    lda s_candidate_z
    jne invalid
    jmp valid
room2:
    lda s_candidate_z+1
    cmp #236
    bcc room2_x
    jne invalid
    lda s_candidate_z
    jne invalid
room2_x:
    lda s_candidate_x+1
    cmp #52
    jcc invalid
    cmp #140
    bcc room2_chamfer
    jne invalid
    lda s_candidate_x
    jne invalid
room2_chamfer:
    ; The radius-four axis-aligned player fits the diagonal x+z<=368
    ; exactly when its centre satisfies x+z<=360. Fractional bits count.
    clc
    lda s_candidate_x
    adc s_candidate_z
    sta s_temp
    lda s_candidate_x+1
    adc s_candidate_z+1
    bcc valid                 ; Sum below256 is certainly inside.
    cmp #(360-256)
    bcc valid
    jne invalid
    lda s_temp
    jne invalid
    jmp valid
storage_chamfer:
    ; The storage chamfer X+Z<=240 is inset by both body-axis radii.
    ; Full Q8.8 precision keeps X+Z=232 tangent and rejects the next fraction.
    clc
    lda s_candidate_x
    adc s_candidate_z
    sta s_temp
    lda s_candidate_x+1
    adc s_candidate_z+1
    jcs invalid
    cmp #232
    bcc valid
    jne invalid
    lda s_temp
    jne invalid
    jmp valid
invalid:
    clc
    rts
valid:
    lda figure_visible
    beq second
    ldx #s_candidate_x
    jsr inside_figure
    bcc second
    ; Each collider permits escape only when already inside that same actor.
    ldx #player_x
    jsr inside_figure
    jcc invalid
second:
    lda figure2_visible
    beq permit
    ldx #s_candidate_x
    jsr inside_figure2
    bcc permit
    ldx #player_x
    jsr inside_figure2
    jcc invalid
permit:
    sec
    rts
.endproc

; X is the zero-page base of contiguous Q8.8 x,z. Carry set strictly inside
; the combined player/actor radius-eleven rectangle, with exact Q8.8 bounds.
; Bias by FIGURE_RADIUS: only 0 < delta+radius < 2*radius is inside.
.proc inside_figure
    sec
    lda $00,x
    sbc actor_x
    sta s_temp
    lda $01,x
    sbc actor_x+1
    clc
    adc #FIGURE_RADIUS
    cmp #FIGURE_RADIUS*2
    bcs outside
    ora s_temp
    beq outside
    sec
    lda $02,x
    sbc actor_z
    sta s_temp
    lda $03,x
    sbc actor_z+1
    clc
    adc #FIGURE_RADIUS
    cmp #FIGURE_RADIUS*2
    bcs outside
    ora s_temp
    beq outside
    sec
    rts
outside:
    clc
    rts
.endproc

.proc inside_figure2
    sec
    lda $00,x
    sbc actor2_x
    sta s_temp
    lda $01,x
    sbc actor2_x+1
    clc
    adc #FIGURE_RADIUS
    cmp #FIGURE_RADIUS*2
    bcs outside
    ora s_temp
    beq outside
    sec
    lda $02,x
    sbc actor2_z
    sta s_temp
    lda $03,x
    sbc actor2_z+1
    clc
    adc #FIGURE_RADIUS
    cmp #FIGURE_RADIUS*2
    bcs outside
    ora s_temp
    beq outside
    sec
    rts
outside:
    clc
    rts
.endproc

.proc render_scene
    jsr raster_begin
    lda #0
    sta scene_line_count
    sta scene_rejected_count
    sta scene_edge_index
    sta scene_box_culled_count
    sta scene_box_face_mask
    sta scene_occlusion_test_count
    sta scene_occlusion_rejected_count
    sta scene_occlusion_split_count
    sta scene_occlusion_plane_count
    sta scene_occlusion_active
    sta scene_occlusion_bounds_valid
    sta scene_occlusion_bounds_rejected_count
    sta scene_figure_line_count
    sta scene_figure2_line_count
    sta scene_transformed_points
    sta scene_projected_vertices
    lda figure_draw
    sta scene_figure_draw
    lda figure2_draw
    sta scene_figure2_draw
    lda pickup_visible
    sta scene_pickup_draw
    lda projectile_active
    sta scene_projectile_draw
    jsr projectile_prepare_root
    jsr transform_points
    jsr project_vertices
    jsr visibility_prepare
edge:
    ldx scene_edge_index
    cpx #SCENE_DOOR_EDGE
    bcc door_ready
    cpx #SCENE_DOOR_EDGE_END
    bcs door_ready
    lda door_open
    jne reject
door_ready:
    cpx #SCENE_SIDE_DOOR_EDGE
    bcc side_door_ready
    cpx #SCENE_SIDE_DOOR_EDGE_END
    bcs side_door_ready
    lda side_door_open
    jne reject
side_door_ready:
    lda scene_edge_rooms,x
    and scene_visible_rooms
    jeq reject
    cpx #SCENE_PROJECTILE_EDGE
    bcc second_visibility
    lda scene_projectile_draw
    jeq done
    lda projectile_active
    cmp #2
    bne prepare_edge
    cpx #(SCENE_PROJECTILE_EDGE+2)
    jcs done
    jmp prepare_edge
second_visibility:
    cpx #SCENE_FIGURE2_EDGE
    bcc pickup_visibility
    lda scene_figure2_draw
    bne prepare_edge
    ldx #SCENE_PROJECTILE_EDGE
    stx scene_edge_index
    jmp edge
pickup_visibility:
    cpx #SCENE_PICKUP_EDGE
    bcc figure_visibility
    lda scene_pickup_draw
    bne prepare_edge
    ldx #SCENE_FIGURE2_EDGE
    stx scene_edge_index
    jmp edge
figure_visibility:
    cpx #SCENE_FIGURE_EDGE
    bcc module_visibility
    lda scene_figure_draw
    bne prepare_edge
    ldx #SCENE_PICKUP_EDGE
    stx scene_edge_index
    jmp edge
module_visibility:
    cpx #SCENE_KEYCARD_EDGE
    bcc gpu_visibility
    lda keycard_count
    jne reject
    jmp prepare_edge
gpu_visibility:
    cpx #SCENE_MODULE_EDGE
    bcc prepare_edge
    lda module_count
    jne reject
prepare_edge:
    jsr load_scene_edge
    tax
    lda scene_vertex_front,x
    ldx s_ea
    ora scene_vertex_front,x
    jeq reject
    lda scene_vertex_front,x
    ldx s_eb
    and scene_vertex_front,x
    beq crosses_near
    jsr load_cached_screen
    jmp clip
crosses_near:
    jsr load_camera_edge
    jsr clip_near
    jsr project_camera_edge
clip:
    jsr clip_screen
    jcc reject
    jsr portal_check_edge
    lda portal_result
    cmp #1
    jeq reject
    lda portal_result
    beq draw
    jsr visibility_draw_fragments
    jmp advance
draw:
    jsr emit_clipped_line
    jmp advance
reject:
    inc scene_rejected_count
advance:
    inc scene_edge_index
    lda scene_edge_index
    cmp #SCENE_EDGE_COUNT
    jne edge
done:
    rts
.endproc

.proc emit_clipped_line
    ; Round only after clipping. Whole-pixel rounding before intersection can
    ; collapse nearly vertical/horizontal segments along the viewport border.
    .repeat 4,I
        clc
        lda clipped_screen_x1+I*2
        adc #4
        sta s_temp
        lda clipped_screen_x1+I*2+1
        adc #0
        sta s_temp+1
        .repeat 3
            lsr s_temp+1
            ror s_temp
        .endrepeat
        lda s_temp
        sta line_x1+I
    .endrepeat
    jsr render_line
    inc scene_line_count
    lda scene_edge_index
    cmp #SCENE_FIGURE_EDGE
    bcc done
    cmp #SCENE_FIGURE_EDGE_END
    bcs second
    inc scene_figure_line_count
    rts
second:
    cmp #SCENE_FIGURE2_EDGE
    bcc done
    cmp #SCENE_FIGURE2_EDGE_END
    bcs done
    inc scene_figure2_line_count
done:
    rts
.endproc

.proc transform_points
    ; Floor changes once at the room entrance; height is shared by every
    ; projection and world-space visibility test in this picture.
    lda #0
    sta s_camera_y
    lda #2
    sta s_camera_y+1
    lda player_z+1
    cmp #176
    bcc floor_ready
    lda #128
    sta s_camera_y
floor_ready:
    ; Clamp externally selected poses to neutral, then retain one joint-table
    ; offset throughout the picture. The actor itself is updated at its boundary.
    ldx actor_pose
    cpx #SCENE_FIGURE_POSE_COUNT
    bcc pose_valid
    ldx #0
pose_valid:
    lda scene_pose_base,x
    sta s_pose_offset
    clc
    lda actor_x
    adc #8
    sta scene_actor_x_q4
    lda actor_x+1
    adc #0
    sta scene_actor_x_q4+1
    clc
    lda actor_z
    adc #8
    sta scene_actor_z_q4
    lda actor_z+1
    adc #0
    sta scene_actor_z_q4+1
    .repeat 4
        lsr scene_actor_x_q4+1
        ror scene_actor_x_q4
        lsr scene_actor_z_q4+1
        ror scene_actor_z_q4
    .endrepeat
    ldx actor2_pose
    cpx #SCENE_FIGURE_POSE_COUNT
    bcc second_pose_valid
    ldx #0
second_pose_valid:
    lda scene_pose2_base,x
    sta s_pose2_offset
    clc
    lda actor2_x
    adc #8
    sta scene_actor2_x_q4
    lda actor2_x+1
    adc #0
    sta scene_actor2_x_q4+1
    clc
    lda actor2_z
    adc #8
    sta scene_actor2_z_q4
    lda actor2_z+1
    adc #0
    sta scene_actor2_z_q4+1
    .repeat 4
        lsr scene_actor2_x_q4+1
        ror scene_actor2_x_q4
        lsr scene_actor2_z_q4+1
        ror scene_actor2_z_q4
    .endrepeat
    ldx yaw
    lda scene_sin_lo,x
    sta s_sin
    lda scene_sin_hi,x
    sta s_sin+1
    txa
    clc
    adc #64
    tax
    lda scene_sin_lo,x
    sta s_cos
    lda scene_sin_hi,x
    sta s_cos+1
    clc
    lda player_x
    adc #8
    sta s_camera_x
    lda player_x+1
    adc #0
    sta s_camera_x+1
    clc
    lda player_z
    adc #8
    sta s_camera_z
    lda player_z+1
    adc #0
    sta s_camera_z+1
    .repeat 4
        lsr s_camera_x+1
        ror s_camera_x
        lsr s_camera_z+1
        ror s_camera_z
    .endrepeat
    jsr portal_prepare
    jsr scene_prepare_rooms
    lda scene_cull_disabled
    bne objects_ready
    lda scene_figure_draw
    beq second_object
    ldx #0
    lda actor_pose
    jsr portal_actor_visible
    bcs second_object
    lda #0
    sta scene_figure_draw
second_object:
    lda scene_figure2_draw
    beq objects_ready
    ldx #4
    lda actor2_pose
    jsr portal_actor_visible
    bcs objects_ready
    lda #0
    sta scene_figure2_draw
objects_ready:
    jsr projectile_room_visibility
    lda #0
    sta s_point
point:
    ldx s_point
    cpx #SCENE_PROJECTILE_POINT
    bne second_point
    lda scene_projectile_draw
    bne transform
    rts
second_point:
    cpx #SCENE_FIGURE2_POINT
    bne pickup_visibility
    lda scene_figure2_draw
    bne transform
    inc s_point
    jmp point
pickup_visibility:
    cpx #SCENE_PICKUP_POINT
    bcc figure_visibility
    lda scene_pickup_draw
    bne transform
    lda #SCENE_FIGURE2_POINT
    sta s_point
    jmp point
figure_visibility:
    cpx #SCENE_FIGURE_POINT
    bne transform
    lda scene_figure_draw
    bne transform
    inc s_point
    jmp point
transform:
    cpx #SCENE_KEYCARD_POINT
    bcc keycard_point_ready
    cpx #SCENE_KEYCARD_POINT_END
    bcs keycard_point_ready
    lda keycard_count
    jne advance_point
keycard_point_ready:
    cpx #SCENE_DOOR_POINT
    bcc door_point_ready
    cpx #SCENE_DOOR_POINT_END
    bcs door_point_ready
    lda door_open
    jne advance_point
door_point_ready:
    cpx #SCENE_SIDE_DOOR_POINT
    bne side_door_point_ready
    lda side_door_open
    jne advance_point
side_door_point_ready:
    lda scene_point_rooms,x
    and scene_visible_rooms
    jeq advance_point
    inc scene_transformed_points
    cpx #SCENE_PROJECTILE_POINT
    beq projectile_root
    cpx #SCENE_FIGURE2_POINT
    beq second_root
    cpx #SCENE_FIGURE_POINT
    beq actor_root
    lda scene_point_x,x
    sta s_dx
    lda scene_point_z,x
    sta s_dz
    lda #0
    sta s_dx+1
    sta s_dz+1
    .repeat 4
        asl s_dx
        rol s_dx+1
        asl s_dz
        rol s_dz+1
    .endrepeat
    jmp relative
actor_root:
    lda scene_actor_x_q4
    sta s_dx
    lda scene_actor_x_q4+1
    sta s_dx+1
    lda scene_actor_z_q4
    sta s_dz
    lda scene_actor_z_q4+1
    sta s_dz+1
    jmp relative
second_root:
    lda scene_actor2_x_q4
    sta s_dx
    lda scene_actor2_x_q4+1
    sta s_dx+1
    lda scene_actor2_z_q4
    sta s_dz
    lda scene_actor2_z_q4+1
    sta s_dz+1
    jmp relative
projectile_root:
    lda scene_projectile_x_q4
    sta s_dx
    lda scene_projectile_x_q4+1
    sta s_dx+1
    lda scene_projectile_z_q4
    sta s_dz
    lda scene_projectile_z_q4+1
    sta s_dz+1
relative:
    sec
    lda s_dx
    sbc s_camera_x
    sta s_dx
    lda s_dx+1
    sbc s_camera_x+1
    sta s_dx+1
    sec
    lda s_dz
    sbc s_camera_z
    sta s_dz
    lda s_dz+1
    sbc s_camera_z+1
    sta s_dz+1
    ; Camera horizontal X = dx*cos - dz*sin.
    lda s_dx
    sta m_value
    lda s_dx+1
    sta m_value+1
    lda s_cos
    sta m_coeff
    lda s_cos+1
    sta m_coeff+1
    jsr multiply_q12
    lda m_value
    sta s_temp
    lda m_value+1
    sta s_temp+1
    lda s_dz
    sta m_value
    lda s_dz+1
    sta m_value+1
    lda s_sin
    sta m_coeff
    lda s_sin+1
    sta m_coeff+1
    jsr multiply_q12
    ldx s_point
    sec
    lda s_temp
    sbc m_value
    sta scene_point_camera_x_lo,x
    lda s_temp+1
    sbc m_value+1
    sta scene_point_camera_x_hi,x
    ; Forward depth Z = dx*sin + dz*cos.
    lda s_dx
    sta m_value
    lda s_dx+1
    sta m_value+1
    lda s_sin
    sta m_coeff
    lda s_sin+1
    sta m_coeff+1
    jsr multiply_q12
    lda m_value
    sta s_temp
    lda m_value+1
    sta s_temp+1
    lda s_dz
    sta m_value
    lda s_dz+1
    sta m_value+1
    lda s_cos
    sta m_coeff
    lda s_cos+1
    sta m_coeff+1
    jsr multiply_q12
    ldx s_point
    clc
    lda m_value
    adc s_temp
    sta scene_point_camera_z_lo,x
    lda m_value+1
    adc s_temp+1
    sta scene_point_camera_z_hi,x
    cpx #SCENE_FIGURE_POINT
    beq first_frustum
    cpx #SCENE_FIGURE2_POINT
    beq second_frustum
    cpx #SCENE_PICKUP_POINT
    bne advance_point
    jsr pickup_in_frustum
    bcs advance_point
    lda #0
    sta scene_pickup_draw
    lda #SCENE_FIGURE2_POINT
    sta s_point
    jmp point
first_frustum:
    jsr figure_in_frustum
    bcs advance_point
    lda #0
    sta scene_figure_draw
    beq advance_point
second_frustum:
    jsr figure_in_frustum
    bcs advance_point
    lda #0
    sta scene_figure2_draw
advance_point:
    inc s_point
    lda s_point
    cmp #SCENE_POINT_COUNT
    jne point
    rts
.endproc

; Each billboard shares root depth; all six poses fit offset +/-18. A
; 19-unit support margin retains rounding/border cases. These are render-only
; flags: living figures still collide and their attack warnings still publish.
.proc figure_in_frustum
    lda scene_point_camera_z_hi,x
    bmi hidden
    bne sides
    lda scene_point_camera_z_lo,x
    cmp #64
    bcc hidden
sides:
    clc
    lda scene_point_camera_z_lo,x
    adc #<(19*16)
    sta s_temp
    lda scene_point_camera_z_hi,x
    adc #>(19*16)
    sta s_temp+1
    clc
    lda s_temp
    adc scene_point_camera_x_lo,x
    lda s_temp+1
    adc scene_point_camera_x_hi,x
    bmi hidden
    sec
    lda s_temp
    sbc scene_point_camera_x_lo,x
    lda s_temp+1
    sbc scene_point_camera_x_hi,x
    bmi hidden
    sec
    rts
hidden:
    clc
    rts
.endproc

; A conservative support bound for the three-axis cross. Every endpoint
; differs from its root along one world axis by at most six units, so camera
; depth differs by <=6 and either X+Z frustum coordinate by <=6*sqrt(2)<9.
; Nine units also cover fixed-point rounding. The highest point is y16, below
; eye32: anything wholly nearer than depth16 is below the viewport. Reject
; before transforming its other four points or projecting its six vertices.
.proc pickup_in_frustum
    lda scene_point_camera_z_hi,x
    bmi hidden
    bne sides
    lda scene_point_camera_z_lo,x
    cmp #7*16                ; root depth + conservative9 must reach16.
    bcc hidden
sides:
    clc
    lda scene_point_camera_z_lo,x
    adc #9*16
    sta s_temp
    lda scene_point_camera_z_hi,x
    adc #0
    sta s_temp+1
    clc
    lda s_temp
    adc scene_point_camera_x_lo,x
    lda s_temp+1
    adc scene_point_camera_x_hi,x
    bmi hidden
    sec
    lda s_temp
    sbc scene_point_camera_x_lo,x
    lda s_temp+1
    sbc scene_point_camera_x_hi,x
    bmi hidden
    sec
    rts
hidden:
    clc
    rts
.endproc

.proc project_vertices
    lda #0
    sta s_vertex
vertex:
    ldx s_vertex
    cpx #SCENE_PROJECTILE_VERTEX
    bcc second_vertex
    lda scene_projectile_draw
    bne project
    rts
second_vertex:
    cpx #SCENE_FIGURE2_VERTEX
    bcc pickup_visibility
    lda scene_figure2_draw
    bne project
    lda #SCENE_PROJECTILE_VERTEX
    sta s_vertex
    jmp vertex
pickup_visibility:
    cpx #SCENE_PICKUP_VERTEX
    bcc figure_visibility
    lda scene_pickup_draw
    bne project
    lda #SCENE_FIGURE2_VERTEX
    sta s_vertex
    jmp vertex
figure_visibility:
    cpx #SCENE_FIGURE_VERTEX
    bcc project
    lda scene_figure_draw
    bne project
    lda #SCENE_PICKUP_VERTEX
    sta s_vertex
    jmp vertex
project:
    lda #0
    sta scene_vertex_front,x
    cpx #SCENE_KEYCARD_VERTEX
    bcc keycard_vertex_ready
    cpx #SCENE_KEYCARD_VERTEX_END
    bcs keycard_vertex_ready
    lda keycard_count
    jne next
keycard_vertex_ready:
    cpx #SCENE_MODULE_VERTEX
    bcc module_vertex_ready
    cpx #SCENE_MODULE_VERTEX_END
    bcs module_vertex_ready
    lda module_count
    jne next
module_vertex_ready:
    cpx #SCENE_DOOR_VERTEX
    bcc door_vertex_ready
    cpx #SCENE_DOOR_VERTEX_END
    bcs door_vertex_ready
    lda door_open
    jne next
door_vertex_ready:
    cpx #SCENE_SIDE_DOOR_VERTEX
    bcc side_door_vertex_ready
    cpx #SCENE_SIDE_DOOR_VERTEX_END
    bcs side_door_vertex_ready
    lda side_door_open
    jne next
side_door_vertex_ready:
    lda scene_vertex_rooms,x
    and scene_visible_rooms
    jeq next
    jsr vertex_offset
    ldy scene_vertex_point,x
    lda scene_point_camera_z_hi,y
    bmi next
    bne front
    lda scene_point_camera_z_lo,y
    cmp #64
    bcc next
front:
    inc scene_projected_vertices
    lda #1
    sta scene_vertex_front,x
    lda scene_point_camera_z_lo,y
    sta m_den
    lda scene_point_camera_z_hi,y
    sta m_den+1
    ; Figure vertices share a root depth and add their local horizontal
    ; offset in camera space, so the flat skeleton always faces the camera.
    clc
    lda scene_point_camera_x_lo,y
    adc s_local_offset
    sta m_value
    lda scene_point_camera_x_hi,y
    adc s_local_offset+1
    sta m_value+1
    jsr project_value
    ldx s_vertex
    lda m_value
    sta scene_vertex_screen_x_lo,x
    lda m_value+1
    sta scene_vertex_screen_x_hi,x
    jsr height_value
    jsr project_value
    ldx s_vertex
    lda m_value
    sta scene_vertex_screen_y_lo,x
    lda m_value+1
    sta scene_vertex_screen_y_hi,x
next:
    inc s_vertex
    lda s_vertex
    cmp #SCENE_VERTEX_COUNT
    jne vertex
    rts
.endproc

; X=vertex, A=height. X is preserved; Y is scratch for a figure joint.
.segment "BANKCODE"
.proc vertex_height
    cpx #SCENE_PROJECTILE_VERTEX
    bcs projectile
    cpx #SCENE_FIGURE2_VERTEX
    bcs second
    cpx #SCENE_FIGURE_VERTEX
    bcc static
    cpx #SCENE_FIGURE_VERTEX_END
    bcc figure
static:
    lda scene_vertex_height,x
    rts
projectile:
    lda projectile_active
    cmp #2
    bne static
    lda scene_impact_height-SCENE_PROJECTILE_VERTEX,x
    rts
second:
    txa
    clc
    adc s_pose2_offset
    tay
    lda scene_pose_height,y
    clc
    adc #8                  ; second actor's joints are relative to its floor
    rts
figure:
    txa
    clc
    adc s_pose_offset
lookup:
    tay
    lda scene_pose_height,y
    rts
.endproc

; X=vertex, s_local_offset=signed Q4 camera-right offset. X is preserved;
; Y is scratch. Static world vertices always have a zero local offset.
.proc vertex_offset
    lda #0
    sta s_local_offset
    sta s_local_offset+1
    cpx #SCENE_PROJECTILE_VERTEX
    bcs projectile
    cpx #SCENE_FIGURE2_VERTEX
    bcs second
    cpx #SCENE_FIGURE_VERTEX
    bcc done
    cpx #SCENE_FIGURE_VERTEX_END
    bcs done
    txa
    clc
    adc s_pose_offset
    jmp lookup
second:
    txa
    clc
    adc s_pose2_offset
lookup:
    tay
    lda scene_pose_offset_lo,y
    sta s_local_offset
    lda scene_pose_offset_hi,y
    sta s_local_offset+1
done:
    rts
projectile:
    lda projectile_active
    cmp #2
    bne flight_offset
    lda scene_impact_offset_lo-SCENE_PROJECTILE_VERTEX,x
    sta s_local_offset
    lda scene_impact_offset_hi-SCENE_PROJECTILE_VERTEX,x
    sta s_local_offset+1
    rts
flight_offset:
    lda scene_flight_offset_lo-SCENE_PROJECTILE_VERTEX,x
    sta s_local_offset
    lda scene_flight_offset_hi-SCENE_PROJECTILE_VERTEX,x
    sta s_local_offset+1
    rts
.endproc

; X=vertex, returns Q4 eye-height difference, m_den remains unchanged.
.proc height_value
    jsr vertex_height
    sta m_value
    lda #0
    sta m_value+1
    .repeat 4
        asl m_value
        rol m_value+1
    .endrepeat
    sec
    lda s_camera_y
    sbc m_value
    sta m_value
    lda s_camera_y+1
    sbc m_value+1
    sta m_value+1
    rts
.endproc

.segment "CODE"
.proc load_cached_screen
    ldx s_ea
    lda scene_vertex_screen_x_lo,x
    sta clipped_screen_x1
    lda scene_vertex_screen_x_hi,x
    sta clipped_screen_x1+1
    lda scene_vertex_screen_y_lo,x
    sta clipped_screen_y1
    lda scene_vertex_screen_y_hi,x
    sta clipped_screen_y1+1
    ldx s_eb
    lda scene_vertex_screen_x_lo,x
    sta clipped_screen_x2
    lda scene_vertex_screen_x_hi,x
    sta clipped_screen_x2+1
    lda scene_vertex_screen_y_lo,x
    sta clipped_screen_y2
    lda scene_vertex_screen_y_hi,x
    sta clipped_screen_y2+1
    rts
.endproc

.proc load_camera_edge
    ldx s_ea
    jsr vertex_offset
    ldy scene_vertex_point,x
    clc
    lda scene_point_camera_x_lo,y
    adc s_local_offset
    sta s_x1
    lda scene_point_camera_x_hi,y
    adc s_local_offset+1
    sta s_x1+1
    lda scene_point_camera_z_lo,y
    sta s_z1
    lda scene_point_camera_z_hi,y
    sta s_z1+1
    jsr height_value
    lda m_value
    sta s_y1
    lda m_value+1
    sta s_y1+1
    ldx s_eb
    jsr vertex_offset
    ldy scene_vertex_point,x
    clc
    lda scene_point_camera_x_lo,y
    adc s_local_offset
    sta s_x2
    lda scene_point_camera_x_hi,y
    adc s_local_offset+1
    sta s_x2+1
    lda scene_point_camera_z_lo,y
    sta s_z2
    lda scene_point_camera_z_hi,y
    sta s_z2+1
    jsr height_value
    lda m_value
    sta s_y2
    lda m_value+1
    sta s_y2+1
    rts
.endproc

; Exactly one endpoint is behind near Z=4. Move that endpoint onto the
; near plane, interpolating X and Y with signed 32-bit products/division.
.proc clip_near
    lda s_z1+1
    bmi first_behind
    bne swap_front
    lda s_z1
    cmp #64
    bcc first_behind
swap_front:
    ldx #1
swap:
    lda s_x1,x
    ldy s_x2,x
    sta s_x2,x
    sty s_x1,x
    lda s_y1,x
    ldy s_y2,x
    sta s_y2,x
    sty s_y1,x
    lda s_z1,x
    ldy s_z2,x
    sta s_z2,x
    sty s_z1,x
    dex
    bpl swap
first_behind:
    sec
    lda #64
    sbc s_z1
    sta m_factor
    lda #0
    sbc s_z1+1
    sta m_factor+1
    sec
    lda s_z2
    sbc s_z1
    sta m_den
    lda s_z2+1
    sbc s_z1+1
    sta m_den+1
    sec
    lda s_x2
    sbc s_x1
    sta m_value
    lda s_x2+1
    sbc s_x1+1
    sta m_value+1
    jsr scale_delta
    clc
    lda s_x1
    adc m_value
    sta s_x1
    lda s_x1+1
    adc m_value+1
    sta s_x1+1
    sec
    lda s_y2
    sbc s_y1
    sta m_value
    lda s_y2+1
    sbc s_y1+1
    sta m_value+1
    jsr scale_delta
    clc
    lda s_y1
    adc m_value
    sta s_y1
    lda s_y1+1
    adc m_value+1
    sta s_y1+1
    lda #64
    sta s_z1
    lda #0
    sta s_z1+1
    rts
.endproc

.proc project_camera_edge
    lda s_z1
    sta m_den
    lda s_z1+1
    sta m_den+1
    lda s_x1
    sta m_value
    lda s_x1+1
    sta m_value+1
    jsr project_value
    lda m_value
    sta clipped_screen_x1
    lda m_value+1
    sta clipped_screen_x1+1
    lda s_y1
    sta m_value
    lda s_y1+1
    sta m_value+1
    jsr project_value
    lda m_value
    sta clipped_screen_y1
    lda m_value+1
    sta m_value+1
    sta clipped_screen_y1+1
    lda s_z2
    sta m_den
    lda s_z2+1
    sta m_den+1
    lda s_x2
    sta m_value
    lda s_x2+1
    sta m_value+1
    jsr project_value
    lda m_value
    sta clipped_screen_x2
    lda m_value+1
    sta clipped_screen_x2+1
    lda s_y2
    sta m_value
    lda s_y2+1
    sta m_value+1
    jsr project_value
    lda m_value
    sta clipped_screen_y2
    lda m_value+1
    sta clipped_screen_y2+1
    rts
.endproc

; Signed Cohen-Sutherland screen clipping in Q3 pixels, bounds0..1016.
; Coordinates stay16-bit until
; accepted, preventing near-wall projection wraparound into the viewport.
.proc clip_screen
    lda #8
    sta s_clip_count
again:
    lda clipped_screen_x1
    sta s_x1
    lda clipped_screen_x1+1
    sta s_x1+1
    lda clipped_screen_y1
    sta s_y1
    lda clipped_screen_y1+1
    sta s_y1+1
    jsr outcode
    sta s_code1
    lda clipped_screen_x2
    sta s_x1
    lda clipped_screen_x2+1
    sta s_x1+1
    lda clipped_screen_y2
    sta s_y1
    lda clipped_screen_y2+1
    sta s_y1+1
    jsr outcode
    sta s_code2
    ora s_code1
    jeq accept
    lda s_code1
    and s_code2
    jne reject
    lda s_code1
    bne choose_boundary
    ; Make the outside endpoint first. Reversing a line does not affect
    ; geometry; exact raster direction is checked from submitted endpoints.
    lda s_code2
    sta s_code1
    ldx #1
swap:
    lda clipped_screen_x1,x
    ldy clipped_screen_x2,x
    sta clipped_screen_x2,x
    sty clipped_screen_x1,x
    lda clipped_screen_y1,x
    ldy clipped_screen_y2,x
    sta clipped_screen_y2,x
    sty clipped_screen_y1,x
    dex
    bpl swap
choose_boundary:
    lda #0
    sta s_boundary
    sta s_boundary+1
    lda s_code1
    and #12
    beq horizontal
    lda s_code1
    and #8
    beq y_boundary
    lda #$f8
    sta s_boundary
    lda #3
    sta s_boundary+1
y_boundary:
    sec
    lda clipped_screen_x2
    sbc clipped_screen_x1
    sta m_value
    lda clipped_screen_x2+1
    sbc clipped_screen_x1+1
    sta m_value+1
    sec
    lda s_boundary
    sbc clipped_screen_y1
    sta m_factor
    lda s_boundary+1
    sbc clipped_screen_y1+1
    sta m_factor+1
    sec
    lda clipped_screen_y2
    sbc clipped_screen_y1
    sta m_den
    lda clipped_screen_y2+1
    sbc clipped_screen_y1+1
    sta m_den+1
    jsr positive_ratio
    jsr scale_delta
    clc
    lda clipped_screen_x1
    adc m_value
    sta clipped_screen_x1
    lda clipped_screen_x1+1
    adc m_value+1
    sta clipped_screen_x1+1
    lda s_boundary
    sta clipped_screen_y1
    lda s_boundary+1
    sta clipped_screen_y1+1
    jmp next
horizontal:
    lda s_code1
    and #2
    beq x_boundary
    lda #$f8
    sta s_boundary
    lda #3
    sta s_boundary+1
x_boundary:
    sec
    lda clipped_screen_y2
    sbc clipped_screen_y1
    sta m_value
    lda clipped_screen_y2+1
    sbc clipped_screen_y1+1
    sta m_value+1
    sec
    lda s_boundary
    sbc clipped_screen_x1
    sta m_factor
    lda s_boundary+1
    sbc clipped_screen_x1+1
    sta m_factor+1
    sec
    lda clipped_screen_x2
    sbc clipped_screen_x1
    sta m_den
    lda clipped_screen_x2+1
    sbc clipped_screen_x1+1
    sta m_den+1
    jsr positive_ratio
    jsr scale_delta
    clc
    lda clipped_screen_y1
    adc m_value
    sta clipped_screen_y1
    lda clipped_screen_y1+1
    adc m_value+1
    sta clipped_screen_y1+1
    lda s_boundary
    sta clipped_screen_x1
    lda s_boundary+1
    sta clipped_screen_x1+1
next:
    dec s_clip_count
    jne again
reject:
    clc
    rts
accept:
    sec
    rts
.endproc

; Outcode for s_x1/s_y1: left1,right2,above4,below8.
.proc outcode
    ldx #0
    lda s_x1+1
    bmi left
    cmp #3
    bcc check_y
    bne right
    lda s_x1
    cmp #$f9
    bcc check_y
right:
    ldx #2
    bne check_y
left:
    ldx #1
check_y:
    lda s_y1+1
    bmi top
    cmp #3
    bcc done
    bne bottom
    lda s_y1
    cmp #$f9
    bcc done
bottom:
    txa
    ora #8
    rts
top:
    txa
    ora #4
    rts
done:
    txa
    rts
.endproc

.proc positive_ratio
    lda m_factor+1
    bpl den
    sec
    lda #0
    sbc m_factor
    sta m_factor
    lda #0
    sbc m_factor+1
    sta m_factor+1
den:
    lda m_den+1
    bpl done
    sec
    lda #0
    sbc m_den
    sta m_den
    lda #0
    sbc m_den+1
    sta m_den+1
done:
    rts
.endproc

.proc negate_value
    sec
    lda #0
    sbc m_value
    sta m_value
    lda #0
    sbc m_value+1
    sta m_value+1
    rts
.endproc

; Signed16 * signedQ12, nearest rounding, coefficient -4096..4096.
; Input is a world-axis delta: at most156*16, so the unsigned product fits24.
.proc multiply_q12
    lda m_value+1
    eor m_coeff+1
    and #$80
    sta m_sign
    lda m_value+1
    bpl positive_value
    jsr negate_value
positive_value:
    lda m_coeff+1
    bpl positive_coefficient
    sec
    lda #0
    sbc m_coeff
    sta m_coeff
    lda #0
    sbc m_coeff+1
    sta m_coeff+1
positive_coefficient:
    lda m_coeff+1
    cmp #16
    jeq sign
    lda m_value
    sta m_a
    lda m_value+1
    sta m_a+1
    lda m_coeff
    sta m_b
    lda m_coeff+1
    sta m_b+1
    lda #0
    sta m_a+2
    sta m_product
    sta m_product+1
    sta m_product+2
    ldx #12
loop:
    lsr m_b+1
    ror m_b
    bcc no_add
    clc
    lda m_product
    adc m_a
    sta m_product
    lda m_product+1
    adc m_a+1
    sta m_product+1
    lda m_product+2
    adc m_a+2
    sta m_product+2
no_add:
    asl m_a
    rol m_a+1
    rol m_a+2
    dex
    bne loop
    clc
    lda m_product+1
    adc #8
    sta m_product+1
    lda m_product+2
    adc #0
    sta m_product+2
    .repeat 4
        lsr m_product+2
        ror m_product+1
    .endrepeat
    lda m_product+1
    sta m_value
    lda m_product+2
    sta m_value+1
sign:
    lda m_sign
    beq done
    jsr negate_value
done:
    rts
.endproc

; m_value = 512 + round(512*signedQ4 / unsignedQ4 depth), Q3 pixels.
; Depth is >=64. Scene bounds keep this signed16 even outside the screen.
.proc project_value
    lda m_value+1
    and #$80
    sta m_sign
    beq positive
    jsr negate_value
positive:
    ; Only interpolate the reciprocal inside |coordinate| <= depth.
    ; Offscreen scalars retain the exact signed16 projection for clipping.
    lda m_den+1
    bne valid_depth
    lda m_den
    cmp #64
    bcc exact
valid_depth:
    lda m_value+1
    cmp m_den+1
    bcc bounded
    bne exact
    lda m_value
    cmp m_den
    bcc bounded
    bne exact
bounded:
    jsr reciprocal_prepare
    jsr reciprocal_product
    ; Shift the full product by 15+k, with one final nearest rounding.
    ; Drop whole bytes first; the last discarded bit is the rounding carry.
    lda rp_shift
    cmp #16
    bcc below16
    and #7
    tax
    lda m_product+1
    asl
    lda m_product+2
    sta m_product
    lda m_product+3
    sta m_product+1
    txa
    beq rounded
shift16:
    lsr m_product+1
    ror m_product
    dex
    bne shift16
    jmp rounded
below16:
    and #7
    tax
    lda m_product+1
    sta m_product
    lda m_product+2
    sta m_product+1
    lda m_product+3
    sta m_product+2
shift8:
    lsr m_product+2
    ror m_product+1
    ror m_product
    dex
    bne shift8
rounded:
    lda m_product
    adc #0
    sta m_product
    lda m_product+1
    adc #0
    sta m_product+1
    jmp quotient
exact:
    ; abs(value)*512: place the bytes at bit8, then shift once. This is
    ; exactly the old nine-shift numerator, including abs($8000).
    lda m_value
    asl
    sta m_product+1
    lda m_value+1
    rol
    sta m_product+2
    lda #0
    sta m_product
    rol
    sta m_product+3
    jsr round_product
    jsr divide_product
quotient:
    lda m_product
    sta m_value
    lda m_product+1
    sta m_value+1
    lda m_sign
    beq center
    jsr negate_value
center:
    clc
    lda m_value
    adc #0
    sta m_value
    lda m_value+1
    adc #2
    sta m_value+1
    rts
.endproc

; Normalize depth to nearest 9-bit mantissa 512..1023. Cache the resulting
; 16-bit reciprocal round(2^24/mantissa) and shift=15+exponent.
.proc reciprocal_prepare
    lda m_den
    cmp rp_depth
    bne cold
    lda m_den+1
    cmp rp_depth+1
    bne cold
    rts
cold:
    lda m_den
    sta rp_depth
    sta rp_norm
    lda m_den+1
    sta rp_depth+1
    sta rp_norm+1
    ldx #15
    cmp #4
    bcs shrink
grow:
    lda rp_norm+1
    cmp #2
    bcs normalized
    asl rp_norm
    rol rp_norm+1
    dex
    jmp grow
shrink:
    lsr rp_norm+1
    ror rp_norm
    inx
    ; LDA/AND leave the final shifted-out bit in carry for rounding.
    lda rp_norm+1
    and #$fc
    bne shrink
    lda rp_norm
    adc #0
    sta rp_norm
    lda rp_norm+1
    adc #0
    sta rp_norm+1
    lda rp_norm+1
    cmp #4
    bcc normalized
    ; Rounding 1023.5 to1024 renormalizes to512 at the next exponent.
    lsr rp_norm+1
    ror rp_norm
    inx
normalized:
    stx rp_shift
    ldx rp_norm
    lda rp_norm+1
    cmp #3
    bcs upper
    lda reciprocal_lo,x
    sta rp_recip
    lda reciprocal_hi,x
    sta rp_recip+1
    rts
upper:
    lda reciprocal_lo+256,x
    sta rp_recip
    lda reciprocal_hi+256,x
    sta rp_recip+1
    rts
.endproc

; Exact byte multiplication using one quarter-square table:
; a*b = floor((a+b)^2/4) - floor((a-b)^2/4).
; A and rp_byte_b input; low product A, high product X on return.
.proc reciprocal_byte_product
    sta rp_byte_a
    clc
    adc rp_byte_b
    tax
    bcs upper
    lda square_lo,x
    sta rp_mul
    lda square_hi,x
    jmp difference
upper:
    lda square_lo+256,x
    sta rp_mul
    lda square_hi+256,x
difference:
    sta rp_mul+1
    sec
    lda rp_byte_a
    sbc rp_byte_b
    bcs positive
    eor #$ff
    adc #1
positive:
    tax
    sec
    lda rp_mul
    sbc square_lo,x
    sta rp_mul
    lda rp_mul+1
    sbc square_hi,x
    tax
    lda rp_mul
    rts
.endproc

; Exact unsigned16 product into m_product. A zero high input byte skips
; two partial products (common for low-height geometry/figure joints).
.proc reciprocal_product
    lda #0
    sta m_product+2
    sta m_product+3
    lda rp_recip
    sta rp_byte_b
    lda m_value
    jsr reciprocal_byte_product
    sta m_product
    stx m_product+1
    lda rp_recip+1
    sta rp_byte_b
    lda m_value
    jsr reciprocal_byte_product
    clc
    adc m_product+1
    sta m_product+1
    txa
    adc #0
    sta m_product+2
    lda m_value+1
    beq done
    lda rp_recip
    sta rp_byte_b
    lda m_value+1
    jsr reciprocal_byte_product
    clc
    adc m_product+1
    sta m_product+1
    txa
    adc m_product+2
    sta m_product+2
    lda #0
    adc #0
    sta m_product+3
    lda rp_recip+1
    sta rp_byte_b
    lda m_value+1
    jsr reciprocal_byte_product
    clc
    adc m_product+2
    sta m_product+2
    txa
    adc m_product+3
    sta m_product+3
done:
    rts
.endproc

; m_value = round(signed value * unsigned factor / unsigned denominator).
; All callers interpolate within an edge, so quotient fits signed16.
.proc scale_delta
    lda m_value+1
    and #$80
    sta m_sign
    beq positive
    jsr negate_value
positive:
    lda m_value
    sta m_a
    lda m_value+1
    sta m_a+1
    lda m_factor
    sta m_b
    lda m_factor+1
    sta m_b+1
    lda #0
    sta m_a+2
    sta m_a+3
    sta m_product
    sta m_product+1
    sta m_product+2
    sta m_product+3
    ldx #16
loop:
    lsr m_b+1
    ror m_b
    bcc no_add
    clc
    lda m_product
    adc m_a
    sta m_product
    lda m_product+1
    adc m_a+1
    sta m_product+1
    lda m_product+2
    adc m_a+2
    sta m_product+2
    lda m_product+3
    adc m_a+3
    sta m_product+3
no_add:
    asl m_a
    rol m_a+1
    rol m_a+2
    rol m_a+3
    dex
    bne loop
    jsr round_product
    jsr divide_product
    lda m_product
    sta m_value
    lda m_product+1
    sta m_value+1
    lda m_sign
    beq done
    jsr negate_value
done:
    rts
.endproc

.proc round_product
    lda m_den+1
    lsr
    sta m_a+1
    lda m_den
    ror
    sta m_a
    clc
    lda m_product
    adc m_a
    sta m_product
    lda m_product+1
    adc m_a+1
    sta m_product+1
    lda m_product+2
    adc #0
    sta m_product+2
    lda m_product+3
    adc #0
    sta m_product+3
    rts
.endproc

; unsigned32 / unsigned16 -> quotient16 in product0/1, remainder2/3.
.proc divide_product
    ldx #16
loop:
    asl m_product
    rol m_product+1
    rol m_product+2
    rol m_product+3
    bcs subtract
    lda m_product+3
    cmp m_den+1
    bcc next
    bne subtract
    lda m_product+2
    cmp m_den
    bcc next
subtract:
    sec
    lda m_product+2
    sbc m_den
    sta m_product+2
    lda m_product+3
    sbc m_den+1
    sta m_product+3
    inc m_product
next:
    dex
    bne loop
    rts
.endproc



; m_value=(unsigned world coordinate-eye coordinate)*16 for o_axis X/Y/Z.
.segment "BANKCODE"
.proc oc_relative_coordinate
    sta m_value
    lda #0
    sta m_value+1
    .repeat 4
        asl m_value
        rol m_value+1
    .endrepeat
.endproc
; Shared subtraction for static integer points and the rounded Q4 actor root.
.proc oc_relative_q4
    lda o_axis
    beq coordinate_x
    cmp #2
    beq coordinate_y
    sec
    lda m_value
    sbc s_camera_z
    sta m_value
    lda m_value+1
    sbc s_camera_z+1
    sta m_value+1
    rts
coordinate_x:
    sec
    lda m_value
    sbc s_camera_x
    sta m_value
    lda m_value+1
    sbc s_camera_x+1
    sta m_value+1
    rts
coordinate_y:
    sec
    lda m_value
    sbc s_camera_y
    sta m_value
    lda m_value+1
    sbc s_camera_y+1
    sta m_value+1
    rts
.endproc

; Lazy camera-relative world coordinates, preserving the billboard's actual
; camera-right orientation: world offset=(offset*cos,0,-offset*sin).
.segment "CODE"
.proc oc_world_vertex
    ldx o_vertex
    ; Six bytes per vertex exceeds an 8-bit offset once another object is
    ; present. Keep the same packed layout with a full pointer, including carry.
    lda #0
    sta o_world_ptr+1
    txa
    asl
    sta o_world_ptr
    asl
    rol o_world_ptr+1
    clc
    adc o_world_ptr
    sta o_world_ptr
    lda o_world_ptr+1
    adc #0
    sta o_world_ptr+1
    cpx #SCENE_WORLD_INTERNAL_COUNT
    bcs tail
    clc
    lda o_world_ptr
    adc #<o_world
    sta o_world_ptr
    lda o_world_ptr+1
    adc #>o_world
    sta o_world_ptr+1
    jmp address_ready
tail:
    ; Offset still uses the original vertex index, so subtract the prefix
    ; from the alternate base. Cached values and validity stay unchanged.
    clc
    lda o_world_ptr
    adc #<(o_world_tail-SCENE_WORLD_INTERNAL_COUNT*6)
    sta o_world_ptr
    lda o_world_ptr+1
    adc #>(o_world_tail-SCENE_WORLD_INTERNAL_COUNT*6)
    sta o_world_ptr+1
address_ready:
    lda o_world_valid,x
    jeq build
    rts
build:
    lda #1
    sta o_world_valid,x
    lda #0
    sta o_axis
    ldy scene_vertex_point,x
    cpy #SCENE_PROJECTILE_POINT
    beq projectile_x_coordinate
    cpy #SCENE_FIGURE2_POINT
    beq actor2_x_coordinate
    cpy #SCENE_FIGURE_POINT
    beq actor_x_coordinate
    lda scene_point_x,y
    jsr oc_relative_coordinate
    jmp store_x
projectile_x_coordinate:
    lda scene_projectile_x_q4
    sta m_value
    lda scene_projectile_x_q4+1
    sta m_value+1
    jsr oc_relative_q4
    jmp store_x
actor2_x_coordinate:
    lda scene_actor2_x_q4
    sta m_value
    lda scene_actor2_x_q4+1
    sta m_value+1
    jsr oc_relative_q4
    jmp store_x
actor_x_coordinate:
    lda scene_actor_x_q4
    sta m_value
    lda scene_actor_x_q4+1
    sta m_value+1
    jsr oc_relative_q4
store_x:
    ldy #0
    lda m_value
    sta (o_world_ptr),y
    iny
    lda m_value+1
    sta (o_world_ptr),y
    lda #4
    sta o_axis
    ldx o_vertex
    ldy scene_vertex_point,x
    cpy #SCENE_PROJECTILE_POINT
    beq projectile_z_coordinate
    cpy #SCENE_FIGURE2_POINT
    beq actor2_z_coordinate
    cpy #SCENE_FIGURE_POINT
    beq actor_z_coordinate
    lda scene_point_z,y
    jsr oc_relative_coordinate
    jmp store_z
projectile_z_coordinate:
    lda scene_projectile_z_q4
    sta m_value
    lda scene_projectile_z_q4+1
    sta m_value+1
    jsr oc_relative_q4
    jmp store_z
actor2_z_coordinate:
    lda scene_actor2_z_q4
    sta m_value
    lda scene_actor2_z_q4+1
    sta m_value+1
    jsr oc_relative_q4
    jmp store_z
actor_z_coordinate:
    lda scene_actor_z_q4
    sta m_value
    lda scene_actor_z_q4+1
    sta m_value+1
    jsr oc_relative_q4
store_z:
    ldy #4
    lda m_value
    sta (o_world_ptr),y
    iny
    lda m_value+1
    sta (o_world_ptr),y
    lda #2
    sta o_axis
    ldx o_vertex
    jsr vertex_height
    jsr oc_relative_coordinate
    ldy #2
    lda m_value
    sta (o_world_ptr),y
    iny
    lda m_value+1
    sta (o_world_ptr),y
    ldx o_vertex
    jsr vertex_offset
    lda s_local_offset
    ora s_local_offset+1
    beq done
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
    lda (o_world_ptr),y
    adc m_value
    sta (o_world_ptr),y
    iny
    lda (o_world_ptr),y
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
    lda (o_world_ptr),y
    sbc m_value
    sta (o_world_ptr),y
    iny
    lda (o_world_ptr),y
    sbc m_value+1
    sta (o_world_ptr),y
done:
    rts
.endproc

.segment "CODE"

; Signed16 * signed16 -> signed32 m_product. Scene plane inputs fit signed12
; magnitudes, but the general helper is also used by the Q16 interpolator.
.proc oc_multiply
    lda m_value+1
    eor m_coeff+1
    and #$80
    sta m_sign
    lda m_value+1
    bpl value_positive
    jsr negate_value
value_positive:
    lda m_coeff+1
    bpl coefficient_positive
    sec
    lda #0
    sbc m_coeff
    sta m_coeff
    lda #0
    sbc m_coeff+1
    sta m_coeff+1
coefficient_positive:
    jsr oc_unsigned_multiply
    lda m_sign
    beq done
    sec
    .repeat 4,I
        lda #0
        sbc m_product+I
        sta m_product+I
    .endrepeat
done:
    rts
.endproc

.proc oc_unsigned_multiply
    lda m_value
    sta m_a
    lda m_value+1
    sta m_a+1
    lda m_coeff
    sta m_b
    lda m_coeff+1
    sta m_b+1
    lda #0
    sta m_a+2
    sta m_a+3
    sta m_product
    sta m_product+1
    sta m_product+2
    sta m_product+3
    ; Stop at the highest set coefficient bit rather than always doing16.
loop:
    lda m_b
    ora m_b+1
    beq done
    lsr m_b+1
    ror m_b
    bcc no_add
    clc
    .repeat 4,I
        lda m_product+I
        adc m_a+I
        sta m_product+I
    .endrepeat
no_add:
    asl m_a
    rol m_a+1
    rol m_a+2
    rol m_a+3
    jmp loop
done:
    rts
.endproc

; Unsigned fraction o_num/o_den, both32bit, 0<=num<=den.16fractionbits;
; exact1 maps to$ffff. No multiplication or approximate distance truncation.
.proc oc_fraction
    lda #0
    sta o_ratio
    sta o_ratio+1
    .repeat 4,I
        lda o_num+(3-I)
        cmp o_den+(3-I)
        bcc divide
        bne one
    .endrepeat
one:
    lda #$ff
    sta o_ratio
    sta o_ratio+1
    rts
divide:
    ldx #16
loop:
    asl o_num
    rol o_num+1
    rol o_num+2
    rol o_num+3
    .repeat 4,I
        lda o_num+(3-I)
        cmp o_den+(3-I)
        bcc no_subtract
        bne subtract
    .endrepeat
subtract:
    sec
    .repeat 4,I
        lda o_num+I
        sbc o_den+I
        sta o_num+I
    .endrepeat
    sec
    bcs shift
no_subtract:
    clc
shift:
    rol o_ratio
    rol o_ratio+1
    dex
    bne loop
    rts
.endproc


; signed delta * unsignedQ16 fraction, rounded to the nearest Q4 coordinate.
.proc oc_interpolate
    lda o_ratio
    and o_ratio+1
    cmp #$ff
    beq done
    lda m_value+1
    and #$80
    sta m_sign
    beq positive
    jsr negate_value
positive:
    lda o_ratio
    sta m_coeff
    lda o_ratio+1
    sta m_coeff+1
    jsr oc_unsigned_multiply
    clc
    lda m_product+1
    adc #$80
    lda m_product+2
    adc #0
    sta m_value
    lda m_product+3
    adc #0
    sta m_value+1
    lda m_sign
    beq done
    jsr negate_value
done:
    rts
.endproc

.proc oc_draw_camera
    lda #0
    sta s_code1
    lda s_z1+1
    bmi second
    bne first_front
    lda s_z1
    cmp #64
    bcc second
first_front:
    inc s_code1
second:
    lda s_z2+1
    bmi decide
    bne second_front
    lda s_z2
    cmp #64
    bcc decide
second_front:
    lda s_code1
    ora #2
    sta s_code1
decide:
    lda s_code1
    beq done
    cmp #3
    beq project
near:
    jsr clip_near
project:
    jsr project_camera_edge
    jsr clip_screen
    bcc done
    jsr emit_clipped_line
done:
    rts
.endproc

.include "portal.inc"
.include "visibility.inc"

.include "../assets/reciprocal-tables.inc"
.include "../assets/square-low.inc"
.include "rooms.inc"

.segment "BANKCODE"
.proc projectile_prepare_root
    lda projectile_active
    beq done
    ldx #2
axis:
    clc
    lda projectile_x,x
    adc #8
    sta scene_projectile_x_q4,x
    lda projectile_x+1,x
    adc #0
    sta scene_projectile_x_q4+1,x
    .repeat 4
        lsr scene_projectile_x_q4+1,x
        ror scene_projectile_x_q4,x
    .endrepeat
    dex
    dex
    bpl axis
done:
    rts
.endproc

; A three-unit impact billboard bounds both visual states along world Z. Root
; slabs outside that margin assign an entire diamond to one convex cell.
; Near either seam all cell owners remain possible for exact portal clipping.
.proc projectile_room_visibility
    lda scene_projectile_draw
    beq done
    lda scene_cull_disabled
    bne done
    ldx #31
    lda projectile_z+1
    cmp #125
    bcc lower
    cmp #180
    bcs raised
    cmp #131
    bcc test
    cmp #173
    bcs test
    ldx #2
    bne test
lower:
    lda projectile_x+1
    cmp #125
    bcc first
    cmp #180
    bcs card
    cmp #131
    bcc test
    cmp #173
    bcs test
    ldx #8
    bne test
first:
    ldx #1
    bne test
card:
    ldx #16
    bne test
raised:
    ldx #4
test:
    txa
    and scene_visible_rooms
    bne done
    lda #0
    sta scene_projectile_draw
done:
    rts
.endproc

; Flight uses the diamond's four edges. Impact reuses its first two edge
; slots for crossing diagonals through the same four cached vertices.
.proc load_scene_edge
    cpx #SCENE_PROJECTILE_EDGE
    bcc normal
    lda projectile_active
    cmp #2
    bne normal
    txa
    sec
    sbc #SCENE_PROJECTILE_EDGE
    clc
    adc #SCENE_PROJECTILE_VERTEX
    sta s_ea
    adc #2
    sta s_eb
    rts
normal:
    lda scene_edges_a,x
    sta s_ea
    lda scene_edges_b,x
    sta s_eb
    rts
.endproc

.include "../../src/world_burst.inc"

.include "../../src/world_spark.inc"
