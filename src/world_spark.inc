; A short world-space energy spark anchored to the shot's solid intersection.
; Reuse the existing clipped burst pass only AFTER all ordinary geometry.
; Eight actor cache slots are temporary storage, regardless of actor life/state.
; The next world render invalidates them normally. Enemy projectiles are intact.
.import spark_x,spark_z,spark_height,spark_surface
.export draw_world_spark
spark_shift=s_move_x
; The final overlay follows every normal world edge. Its actor front flags
; are dead until the next render, which rebuilds them before ordinary drawing.
; Borrow sixteen such bytes for eight independent Q4 camera depths.
spark_vertex_depth_lo=scene_vertex_front
spark_vertex_depth_hi=scene_vertex_front+8
.export spark_vertex_depth_lo,spark_vertex_depth_hi,spark_vertex_position
.assert SCENE_FIGURE_VERTEX_END-SCENE_FIGURE_VERTEX >= 16,error,"Spark depth scratch must remain inside the first actor's front flags"
spark_tangent_cos=s_temp
spark_depth_delta=s_boundary

.segment "SPARKCODE"
.proc draw_world_spark
    lda spark_surface
    jeq done
    and #$10
    beq side
    lda door_open
    jne done                 ; Do not leave a flash hanging on an opened panel.
side:
.if ::MISSION_ID >= 2
    lda spark_surface
    and #$20
    beq root
    lda side_door_open
    jne done
.endif
root:
    ; Convert the retained Q8.8 intersection to renderer Q12.4.
    lda spark_x
    sta s_dx
    lda spark_x+1
    sta s_dx+1
    lda spark_z
    sta s_dz
    lda spark_z+1
    sta s_dz+1
    ldx #4
convert:
    lsr s_dx+1
    ror s_dx
    lsr s_dz+1
    ror s_dz
    dex
    bne convert
    ; Independent truncation would place a diagonal anchor 1/16 unit inside
    ; X+Z=plane whenever its tangent is fractional. Restore the exact sum by
    ; rounding the complementary Z coordinate up in that case.
    lda spark_surface
    and #3
    cmp #3
    bne relative
    lda spark_x
    and #15
    beq relative
    inc s_dz
    bne relative
    inc s_dz+1
    ; Keep every endpoint on the exact contact plane. The existing cell and
    ; near-plane clippers decide which part of each finite streak is visible.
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
    lda #SCENE_FIGURE_POINT
    sta s_point
    lda #SCENE_FIGURE_VERTEX
    sta burst_vertex_base
    lda spark_height
    sta burst_center_height
    ; Same camera transform as normal world points; this root is independent
    ; of both enemies and remains fixed when the player moves between phases.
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
    ; Do not reject by root depth: a tilted surface can cross the near plane,
    ; leaving an endpoint visible even when the center itself is too close.
    ; Two close-range reductions keep a nearby spark compact. World position
    ; is unchanged; only the short streak lengths shrink below16/8 units.
    lda #0
    sta spark_shift
    lda scene_point_camera_z_hi,x
    bmi closest
    bne size_ready
    inc spark_shift
    lda scene_point_camera_z_lo,x
    cmp #128
    bcs size_ready
closest:
    lda #2
    sta spark_shift
size_ready:
    ; The first four rays share one center vertex and its exact portal code.
    ; Only the second phase needs eight distinct fragment endpoints.
    lda #12
    ldy #5
    ldx frame_feedback
    cpx #6
    beq :+
    lda #20
    ldy #8
:
    sta burst_phase
    sty burst_vertex_count
.if ::MISSION_ID < 2
    ; All spark endpoints are at least29 units high; every rack tops out at24.
    ; The horizontal eye is32/40, so no eye-to-spark ray crosses rack volume.
    ; Retain exact portal/closed-door clipping but bypass irrelevant rack planes.
    lda scene_occlusion_active
    pha
    lda #0
    sta scene_occlusion_active
    jsr draw_burst_geometry
    pla
    sta scene_occlusion_active
    rts
.else
    jmp draw_burst_geometry
.endif
done:
    rts
.endproc

; X selects a burst vertex. Return its scaled tangent offset and absolute
; world height in Q4, retaining fractional heights at close range.
.proc spark_vertex_offsets
    lda burst_height,x
    sta m_value
    lda #0
    bit m_value
    bpl :+
    lda #$ff
:
    sta m_value+1
    .repeat 4
        asl m_value
        rol m_value+1
    .endrepeat
    ldy spark_shift
    beq height
scale:
    lda s_local_offset+1
    cmp #$80
    ror s_local_offset+1
    ror s_local_offset
    lda m_value+1
    cmp #$80
    ror m_value+1
    ror m_value
    dey
    bne scale
height:
    lda burst_center_height
    sta s_temp
    lda #0
    sta s_temp+1
    .repeat 4
        asl s_temp
        rol s_temp+1
    .endrepeat
    clc
    lda m_value
    adc s_temp
    sta m_value
    lda m_value+1
    adc s_temp+1
    sta m_value+1
    rts
.endproc

; Place a vertex in the contact plane, then rotate its tangent independently
; into camera X and depth. Cardinal planes need the same two multiplies as
; the old billboard; the diagonal adds one normalization multiply. All world
; offsets and root coordinates remain signed Q4. X+Z uses equal/opposite
; integer offsets so quantization can never push a tip through its wall.
.proc spark_vertex_position
    lda spark_surface
    and #3
    cmp #3
    bne tangent_ready
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda #<$0b50             ; Nearest Q12 coefficient to 1/sqrt(2).
    sta m_coeff
    lda #>$0b50
    sta m_coeff+1
    jsr multiply_q12
    lda m_value
    sta s_local_offset
    lda m_value+1
    sta s_local_offset+1
tangent_ready:
    ; World tangent: X wall(0,t), Z wall(t,0), X+Z wall(t,-t).
    lda #0
    sta m_value
    sta m_value+1
    lda spark_surface
    and #3
    cmp #1
    beq world_x
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
world_x:
    ldy #0
    clc
    lda s_dx
    adc m_value
    sta (o_world_ptr),y
    iny
    lda s_dx+1
    adc m_value+1
    sta (o_world_ptr),y
    lda #0
    sta m_value
    sta m_value+1
    lda spark_surface
    and #3
    cmp #2
    beq world_z
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda spark_surface
    and #3
    cmp #3
    bne world_z
    jsr negate_value
world_z:
    ldy #4
    clc
    lda s_dz
    adc m_value
    sta (o_world_ptr),y
    iny
    lda s_dz+1
    adc m_value+1
    sta (o_world_ptr),y

    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda s_cos
    sta m_coeff
    lda s_cos+1
    sta m_coeff+1
    jsr multiply_q12
    lda m_value
    sta spark_tangent_cos
    lda m_value+1
    sta spark_tangent_cos+1
    lda s_local_offset
    sta m_value
    lda s_local_offset+1
    sta m_value+1
    lda s_sin
    sta m_coeff
    lda s_sin+1
    sta m_coeff+1
    jsr multiply_q12        ; m_value = tangent*sin, s_temp = tangent*cos.
    lda spark_surface
    and #3
    cmp #1
    beq x_plane
    cmp #2
    beq z_plane
    ; Diagonal camera delta X=t*cos+t*sin, depth=t*sin-t*cos.
    sec
    lda m_value
    sbc spark_tangent_cos
    sta spark_depth_delta
    lda m_value+1
    sbc spark_tangent_cos+1
    sta spark_depth_delta+1
    clc
    lda m_value
    adc spark_tangent_cos
    sta m_value
    lda m_value+1
    adc spark_tangent_cos+1
    sta m_value+1
    jmp camera_ready
x_plane:
    ; Camera delta X=-t*sin, depth=t*cos.
    lda spark_tangent_cos
    sta spark_depth_delta
    lda spark_tangent_cos+1
    sta spark_depth_delta+1
    jsr negate_value
    jmp camera_ready
z_plane:
    ; Camera delta X=t*cos, depth=t*sin.
    lda m_value
    sta spark_depth_delta
    lda m_value+1
    sta spark_depth_delta+1
    lda spark_tangent_cos
    sta m_value
    lda spark_tangent_cos+1
    sta m_value+1
camera_ready:
    ldx s_vertex
    ldy s_point
    clc
    lda scene_point_camera_x_lo,y
    adc m_value
    sta scene_vertex_screen_x_lo,x
    lda scene_point_camera_x_hi,y
    adc m_value+1
    sta scene_vertex_screen_x_hi,x
    clc
    lda scene_point_camera_z_lo,y
    adc spark_depth_delta
    sta spark_vertex_depth_lo,x
    lda scene_point_camera_z_hi,y
    adc spark_depth_delta+1
    sta spark_vertex_depth_hi,x
    rts
.endproc

; The common edge loader has already copied X/Y. Only spark endpoints have
; distinct depth; enemy death bursts retain the original shared-root path.
.proc spark_load_depth
    lda spark_vertex_depth_lo,x
    sta s_z2
    lda spark_vertex_depth_hi,x
    sta s_z2+1
    ldx s_ea
    lda spark_vertex_depth_lo,x
    sta s_z1
    lda spark_vertex_depth_hi,x
    sta s_z1+1
    rts
.endproc
