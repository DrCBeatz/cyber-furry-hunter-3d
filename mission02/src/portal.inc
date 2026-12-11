; Visibility through two aligned X64..96 openings joining three convex cells.
; Both rooms have a separate X+Z chamfer plane; the corridor is rectangular.
; Each visible source interval is clipped to its actual cell, and the remote
; interval is additionally clipped to the four eye/aperture half-spaces.
; Returned intervals use the ORIGINAL edge parameter, allowing later box
; occlusion to subtract its shadow interval without reclassifying vertices.
;
; Public: portal_prepare once after camera/world-cache setup; portal_clip_edge
; consumes s_ea/s_eb and returns portal_count (0..3), portal_lo/hi slots at 0,2,4.
; portal_result = 0 whole edge, 1 hidden, 2 partial. Inclusive bounds retain
; tangencies. Zero-distance cones retain exact doorway seam visibility.
; Clobbers only registers, m_* and o_* arithmetic scratch and private portal_*.
; Preserves projected screen endpoints, source indices and camera/trig state.
.export portal_prepare,portal_clip_edge,portal_count,portal_lo,portal_hi,portal_result
.export portal_actor_visible,portal_actor_test_count,portal_actor_rejected_count
.export portal_side,portal_door_distance,portal_test_count,portal_rejected_count,portal_partial_count
.assert SCENE_VERTEX_COUNT <= 128,error,"Portal vertex offsets support at most128vertices"

.segment "BSS"
portal_count: .res 1
portal_result: .res 1
portal_lo: .res 6
portal_hi: .res 6
portal_side: .res 1                 ; 0 first room, 1 corridor, 2 second room
portal_door_distance: .res 2        ; abs(128-eyeZ), Q4
portal_door2_distance: .res 2       ; abs(176-eyeZ), Q4
portal_test_count: .res 1
portal_rejected_count: .res 1
portal_partial_count: .res 1
portal_valid: .res SCENE_VERTEX_COUNT ; bit0 cell codes, bits1..4 cone planes
portal_room_codes: .res SCENE_VERTEX_COUNT
portal_corridor_codes: .res SCENE_VERTEX_COUNT
portal_room2_codes: .res SCENE_VERTEX_COUNT
portal_cone_tag: .res SCENE_VERTEX_COUNT ; target cell associated with cached cone planes
portal_cone_distances: .res 4*SCENE_VERTEX_COUNT*4
portal_cone_a: .res 24             ; signed Q4 coefficient for relative X/Y
portal_cone_b: .res 24             ; signed Q4 coefficient for relative Z
portal_absolute: .res 12         ; absolute world xyz endpoints, signed Q4
portal_codes_a: .res 3           ; first room, corridor, second room
portal_codes_b: .res 3
portal_endpoint: .res 1          ; endpoint byte offset 0/6
portal_cell: .res 1              ; current target cell 0/1/2
portal_plane: .res 1
portal_mask: .res 1
portal_union_code: .res 1
portal_low: .res 2
portal_high: .res 2
portal_d0: .res 4
portal_d1: .res 4
portal_outside0: .res 1
portal_temp: .res 4
portal_code: .res 1
portal_axis: .res 1
portal_bound: .res 2
portal_source_vertex: .res 1
portal_slot: .res 1
portal_coeff_offset: .res 1
portal_near: .res 2
portal_far: .res 2
portal_left: .res 2
portal_right: .res 2
portal_direction: .res 3
portal_same_jamb: .res 3
portal_bottom: .res 3             ; selected aperture bottom, low Q4 byte (0/$80)

portal_actor_root: .res 4
portal_actor_radius: .res 2
portal_actor_pose: .res 1
portal_actor_target: .res 1
portal_actor_plane: .res 1
portal_actor_coeff: .res 1
portal_actor_sum: .res 4
portal_actor_test_count: .res 1
portal_actor_rejected_count: .res 1

.segment "BANKCODE"
.proc portal_prepare
    lda #0
    sta portal_test_count
    sta portal_rejected_count
    sta portal_partial_count
    sta portal_actor_test_count
    sta portal_actor_rejected_count
    ldx #SCENE_VERTEX_COUNT-1
clear:
    sta portal_valid,x
    sta o_world_valid,x
    dex
    bpl clear
    ; Classify the camera. At legal exact seams the hall is a valid near
    ; cell; a zero-distance aperture cone still admits both neighboring cells.
    lda #1
    sta portal_side
    lda s_camera_z+1
    cmp #8
    bcc first_room
    cmp #11
    bcc side_ready
    bne second_room
    lda s_camera_z
    beq side_ready
second_room:
    lda #2
    bne set_side
first_room:
    lda #0
set_side:
    sta portal_side
side_ready:
    sec
    lda #0
    sbc s_camera_z
    sta portal_door_distance
    lda #8
    sbc s_camera_z+1
    sta portal_door_distance+1
    bpl first_abs
    sec
    lda #0
    sbc portal_door_distance
    sta portal_door_distance
    lda #0
    sbc portal_door_distance+1
    sta portal_door_distance+1
first_abs:
    sec
    lda #0
    sbc s_camera_z
    sta portal_door2_distance
    lda #11
    sbc s_camera_z+1
    sta portal_door2_distance+1
    bpl second_abs
    sec
    lda #0
    sbc portal_door2_distance
    sta portal_door2_distance
    lda #0
    sbc portal_door2_distance+1
    sta portal_door2_distance+1
second_abs:
    lda #0
    sta portal_cell
cell:
    jsr portal_prepare_cell
    inc portal_cell
    lda portal_cell
    cmp #3
    bne cell
    rts
.endproc

; Intersect angular aperture ranges before edge drawing. For two parallel
; equal-width doors, each side chooses its tighter near/far half-space.
; Off-axis views must not use the farther aperture alone.
.proc portal_prepare_cell
    ldx portal_cell
    lda #0
    sta portal_direction,x
    txa
    cmp portal_side
    bcs direction_ready
    lda #$ff
    sta portal_direction,x
 direction_ready:
    txa
    asl
    asl
    asl
    sta portal_coeff_offset
    ; One-door defaults: cell0 uses z128, cell2 uses z176; the hall uses
    ; the door bordering the camera's room. Near==far marks one aperture.
    lda portal_cell
    beq first_door
    cmp #2
    beq second_door
    lda portal_side
    cmp #2
    beq second_door
first_door:
    ldx portal_cell
    lda #0
    sta portal_bottom,x
    lda portal_door_distance
    sta portal_near
    sta portal_far
    lda portal_door_distance+1
    sta portal_near+1
    sta portal_far+1
    jmp two_doors
second_door:
    ldx portal_cell
    lda #<(8*16)
    sta portal_bottom,x
    lda portal_door2_distance
    sta portal_near
    sta portal_far
    lda portal_door2_distance+1
    sta portal_near+1
    sta portal_far+1
two_doors:
    lda portal_side
    bne from_second
    lda portal_cell
    cmp #2
    bne choose_planes
    lda portal_door_distance
    sta portal_near
    lda portal_door_distance+1
    sta portal_near+1
    jmp choose_planes
from_second:
    cmp #2
    bne choose_planes
    lda portal_cell
    bne choose_planes
    lda portal_door2_distance
    sta portal_near
    lda portal_door2_distance+1
    sta portal_near+1
choose_planes:
    lda portal_far
    sta portal_left
    sta portal_right
    lda portal_far+1
    sta portal_left+1
    sta portal_right+1
    ; eyeX<64: near left jamb is the tighter lower angular bound.
    lda s_camera_x+1
    cmp #>(64*16)
    bcs right_test
    lda portal_near
    sta portal_left
    lda portal_near+1
    sta portal_left+1
right_test:
    ; eyeX>96: near right jamb is the tighter upper angular bound.
    lda s_camera_x+1
    cmp #>(96*16)
    bcc distances
    bne near_right
    lda s_camera_x
    beq distances
near_right:
    lda portal_near
    sta portal_right
    lda portal_near+1
    sta portal_right+1
distances:
    ldx portal_cell
    lda #0
    sta portal_same_jamb,x
    lda portal_left
    cmp portal_right
    bne coefficients
    lda portal_left+1
    cmp portal_right+1
    bne coefficients
    inc portal_same_jamb,x
coefficients:
    ldx portal_coeff_offset
    lda portal_left
    sta portal_cone_a,x
    lda portal_left+1
    sta portal_cone_a+1,x
    sec
    lda #0
    sbc portal_right
    sta portal_cone_a+2,x
    lda #0
    sbc portal_right+1
    sta portal_cone_a+3,x
    lda portal_far
    sta portal_cone_a+4,x
    lda portal_far+1
    sta portal_cone_a+5,x
    sec
    lda #0
    sbc portal_far
    sta portal_cone_a+6,x
    lda #0
    sbc portal_far+1
    sta portal_cone_a+7,x
    ; Horizontal B terms use the shared X64..96 bounds of both openings.
    lda s_camera_x
    sta portal_cone_b,x
    sec
    lda s_camera_x+1
    sbc #>(64*16)
    sta portal_cone_b+1,x
    sec
    lda #0
    sbc s_camera_x
    sta portal_cone_b+2,x
    lda #>(96*16)
    sbc s_camera_x+1
    sta portal_cone_b+3,x
    ; Vertical coefficients use the actual camera height. For this bounded
    ; map the farther door gives both tighter vertical planes: from room0
    ; its bottom8 is above the near bottom0; from room2 eyeY40 and Dnear<=64
    ; imply 40/(Dnear+48)<=32/Dnear (valid through Dnear192). Both tops48
    ; are above eyeY32/40. The single-door hall path retains its own bottom.
    ldy portal_cell
    sec
    lda s_camera_y
    sbc portal_bottom,y
    sta portal_cone_b+4,x
    lda s_camera_y+1
    sbc #0
    sta portal_cone_b+5,x
    sec
    lda #<(48*16)
    sbc s_camera_y
    sta portal_cone_b+6,x
    lda #>(48*16)
    sbc s_camera_y+1
    sta portal_cone_b+7,x
    ldy portal_cell
    lda portal_direction,y
    beq done
    lda #4
    sta portal_axis
negate:
    sec
    lda #0
    sbc portal_cone_b,x
    sta portal_cone_b,x
    lda #0
    sbc portal_cone_b+1,x
    sta portal_cone_b+1,x
    inx
    inx
    dec portal_axis
    bne negate
done:
    rts
.endproc

; Conservative whole-actor rejection before root transform / joint projection.
; Input X=0 first actor or4 second actor, A=pose. These offsets index the
; contiguous rounded Q4 scene_actor_[x,z] roots. First actor belongs to cell0,
; second to cell2. C clear only when the entire actor AABB lies outside a
; composite horizontal aperture plane. C set means keep, not proof visible.
; Private BSS only; clobbers registers and m_* arithmetic scratch. Cell/plane
; cache ownership, camera/trig and rounded actor roots remain unchanged.
.proc portal_actor_visible
    sta portal_actor_pose
    txa
    beq target_ready
    lda #2
target_ready:
    sta portal_actor_target
    cmp portal_side
    jeq keep
    lda scene_actor_x_q4,x
    sta portal_actor_root
    lda scene_actor_x_q4+1,x
    sta portal_actor_root+1
    lda scene_actor_z_q4,x
    sta portal_actor_root+2
    lda scene_actor_z_q4+1,x
    sta portal_actor_root+3
    ; Actual local offsets fit7units, or18for strike/death. The added quarter
    ; unit guards the rounded root and fixed-point billboard displacement.
    lda portal_actor_pose
    cmp #4
    lda #<(7*16+4)
    ldy #>(7*16+4)
    bcc radius_ready
    lda #<(18*16+4)
    ldy #>(18*16+4)
radius_ready:
    sta portal_actor_radius
    sty portal_actor_radius+1
    lda portal_actor_target
    bne second_room
    ; A crossing limb could lie in a nearer cell with a different cone.
    ; Only use this certificate when the whole Z support stays in its room.
    clc
    lda portal_actor_root+2
    adc portal_actor_radius
    sta m_value
    lda portal_actor_root+3
    adc portal_actor_radius+1
    cmp #8                       ; z128 Q4
    bcc inside_room
    jne keep
    lda m_value
    jne keep
    jmp inside_room
second_room:
    sec
    lda portal_actor_root+2
    sbc portal_actor_radius
    lda portal_actor_root+3
    sbc portal_actor_radius+1
    jmi keep
    cmp #11                      ; z176 Q4
    jcc keep
inside_room:
    inc portal_actor_test_count
    sec
    lda portal_actor_root
    sbc s_camera_x
    sta portal_actor_root
    lda portal_actor_root+1
    sbc s_camera_x+1
    sta portal_actor_root+1
    sec
    lda portal_actor_root+2
    sbc s_camera_z
    sta portal_actor_root+2
    lda portal_actor_root+3
    sbc s_camera_z+1
    sta portal_actor_root+3
    lda portal_actor_target
    asl
    asl
    asl
    sta portal_actor_coeff
    lda #0
    sta portal_actor_plane
plane:
    ldx portal_actor_coeff
    lda portal_cone_a,x
    sta m_coeff
    lda portal_cone_a+1,x
    sta m_coeff+1
    ldy #0                       ; relative X support maximizes A*X
    jsr support
    jsr oc_multiply
    .repeat 4,I
        lda m_product+I
        sta portal_actor_sum+I
    .endrepeat
    ldx portal_actor_coeff
    lda portal_cone_b,x
    sta m_coeff
    lda portal_cone_b+1,x
    sta m_coeff+1
    ldy #2                       ; relative Z support maximizes B*Z
    jsr support
    jsr oc_multiply
    clc
    .repeat 4,I
        lda m_product+I
        adc portal_actor_sum+I
        sta portal_actor_sum+I
    .endrepeat
    bmi rejected
    inc portal_actor_coeff
    inc portal_actor_coeff
    inc portal_actor_plane
    lda portal_actor_plane
    cmp #2
    bne plane
keep:
    sec
    rts
rejected:
    inc portal_actor_rejected_count
    clc
    rts
support:
    ; AABB support coordinate chosen independently for each signed coefficient.
    lda m_coeff+1
    bmi lower
    clc
    lda portal_actor_root,y
    adc portal_actor_radius
    sta m_value
    lda portal_actor_root+1,y
    adc portal_actor_radius+1
    sta m_value+1
    rts
lower:
    sec
    lda portal_actor_root,y
    sbc portal_actor_radius
    sta m_value
    lda portal_actor_root+1,y
    sbc portal_actor_radius+1
    sta m_value+1
    rts
.endproc

.proc portal_clip_edge
    inc portal_test_count
    lda #0
    sta portal_count
    sta portal_endpoint
    lda s_ea
    sta o_vertex
    jsr portal_load_endpoint
    lda #6
    sta portal_endpoint
    lda s_eb
    sta o_vertex
    jsr portal_load_endpoint
    ; A convex near cell needs no further clipping when both endpoints fit.
    ldx portal_side
    lda portal_codes_a,x
    ora portal_codes_b,x
    jeq whole
regions:
    lda #0
    sta portal_cell
cell:
    jsr portal_clip_cell
    bcc next
    ldx portal_count
    txa
    asl
    tax
    lda portal_low
    sta portal_lo,x
    lda portal_low+1
    sta portal_lo+1,x
    lda portal_high
    sta portal_hi,x
    lda portal_high+1
    sta portal_hi+1,x
    inc portal_count
next:
    inc portal_cell
    lda portal_cell
    cmp #3
    bne cell
    lda portal_count
    jeq hidden
    cmp #1
    jeq classify
    ; Three source intervals at most: sort ascending by low endpoint.
    ldx #0
    jsr portal_sort_pair
    lda portal_count
    cmp #3
    bne merge_start
    ldx #2
    jsr portal_sort_pair
    ldx #0
    jsr portal_sort_pair
merge_start:
    lda portal_count
    asl
    sta portal_slot
    lda #0
    sta portal_axis               ; output interval byte offset
    lda #2
    sta portal_endpoint           ; next source interval byte offset
merge_next:
    ldx portal_axis
    ldy portal_endpoint
    lda portal_hi+1,x
    cmp portal_lo+1,y
    bcc disjoint
    bne overlap
    lda portal_hi,x
    cmp portal_lo,y
    bcc disjoint
overlap:
    lda portal_hi+1,x
    cmp portal_hi+1,y
    bcc high_copy
    bne advance_merge
    lda portal_hi,x
    cmp portal_hi,y
    bcs advance_merge
high_copy:
    lda portal_hi,y
    sta portal_hi,x
    lda portal_hi+1,y
    sta portal_hi+1,x
    jmp advance_merge
disjoint:
    inx
    inx
    stx portal_axis
    lda portal_lo,y
    sta portal_lo,x
    lda portal_lo+1,y
    sta portal_lo+1,x
    lda portal_hi,y
    sta portal_hi,x
    lda portal_hi+1,y
    sta portal_hi+1,x
advance_merge:
    inc portal_endpoint
    inc portal_endpoint
    lda portal_endpoint
    cmp portal_slot
    bcc merge_next
    lda portal_axis
    lsr
    clc
    adc #1
    sta portal_count
classify:
    lda portal_count
    cmp #1
    bne partial
    lda portal_lo
    ora portal_lo+1
    bne partial
    lda portal_hi
    and portal_hi+1
    cmp #$ff
    bne partial
whole:
    lda #1
    sta portal_count
    lda #0
    sta portal_result
    sta portal_lo
    sta portal_lo+1
    lda #$ff
    sta portal_hi
    sta portal_hi+1
    rts
hidden:
    inc portal_rejected_count
    lda #1
    sta portal_result
    rts
partial:
    inc portal_partial_count
    lda #2
    sta portal_result
    rts
.endproc

; Sort interval X against the next interval X+2, retaining all endpoint bits.
.proc portal_sort_pair
    lda portal_lo+1,x
    cmp portal_lo+3,x
    bcc done
    bne swap
    lda portal_lo,x
    cmp portal_lo+2,x
    bcc done
    beq done
swap:
    .repeat 2,I
        lda portal_lo+I,x
        sta portal_temp
        lda portal_lo+2+I,x
        sta portal_lo+I,x
        lda portal_temp
        sta portal_lo+2+I,x
        lda portal_hi+I,x
        sta portal_temp
        lda portal_hi+2+I,x
        sta portal_hi+I,x
        lda portal_temp
        sta portal_hi+2+I,x
    .endrepeat
done:
    rts
.endproc

; Load absolute endpoint coordinates and cached cell outcodes. The shared
; o_world cache remains camera-relative; no projection state is changed.
.proc portal_load_endpoint
    jsr oc_world_vertex
    ldx portal_endpoint
    ldy #0
    clc
    lda (o_world_ptr),y
    adc s_camera_x
    sta portal_absolute,x
    iny
    lda (o_world_ptr),y
    adc s_camera_x+1
    sta portal_absolute+1,x
    iny
    clc
    lda (o_world_ptr),y
    adc s_camera_y
    sta portal_absolute+2,x
    iny
    lda (o_world_ptr),y
    adc s_camera_y+1
    sta portal_absolute+3,x
    iny
    clc
    lda (o_world_ptr),y
    adc s_camera_z
    sta portal_absolute+4,x
    iny
    lda (o_world_ptr),y
    adc s_camera_z+1
    sta portal_absolute+5,x
    ldx o_vertex
    lda portal_valid,x
    and #1
    bne codes
    lda portal_valid,x
    ora #1
    sta portal_valid,x
    ; Static vertices never change cell membership. The generated $ff
    ; sentinel keeps both moving billboards on the exact runtime path.
    lda scene_portal_room_code,x
    cmp #$ff
    beq dynamic_codes
    sta portal_room_codes,x
    lda scene_portal_corridor_code,x
    sta portal_corridor_codes,x
    lda scene_portal_room2_code,x
    sta portal_room2_codes,x
    jmp codes
dynamic_codes:
    lda #0
    sta portal_cell
build:
    jsr portal_cell_code
    ldx o_vertex
    ldy portal_cell
    bne not_first
    lda portal_code
    sta portal_room_codes,x
    jmp next_cell
not_first:
    cpy #1
    bne second_room
    lda portal_code
    sta portal_corridor_codes,x
    jmp next_cell
second_room:
    lda portal_code
    sta portal_room2_codes,x
next_cell:
    inc portal_cell
    lda portal_cell
    cmp #3
    bne build
codes:
    ldx o_vertex
    lda portal_endpoint
    bne second
    lda portal_room_codes,x
    sta portal_codes_a
    lda portal_corridor_codes,x
    sta portal_codes_a+1
    lda portal_room2_codes,x
    sta portal_codes_a+2
    rts
second:
    lda portal_room_codes,x
    sta portal_codes_b
    lda portal_corridor_codes,x
    sta portal_codes_b+1
    lda portal_room2_codes,x
    sta portal_codes_b+2
    rts
.endproc

; Outcode bits correspond to the six closed cell planes, plus bit64 for
; the room-specific diagonal wall (X+Z<=288 or368). Distances here need
; only signed16; cross products for the aperture retain all signed32 bits.
.proc portal_cell_code
    lda #0
    sta portal_code
    sta portal_plane
    lda #1
    sta portal_mask
plane:
    jsr portal_bound_distance
    lda m_value+1
    cmp #$80
    bcc inside
    lda portal_code
    ora portal_mask
    sta portal_code
inside:
    asl portal_mask
    inc portal_plane
    lda portal_plane
    ldx portal_cell
    cmp portal_plane_count,x
    bne plane
    rts
.endproc

; portal_cell0..2, portal_plane0..6, portal_endpoint0/6 -> m_value signed16.
.proc portal_bound_distance
    ldx portal_plane
    cpx #6
    jeq diagonal
    lda portal_bound_axis,x
    clc
    adc portal_endpoint
    tay
    lda portal_cell
    tay
    txa
    clc
    adc portal_bound_offset,y
    tax
    ldy portal_plane
    lda portal_bound_axis,y
    clc
    adc portal_endpoint
    tay
table:
    lda portal_bound_lo,x
    sta portal_bound
    lda portal_bound_hi,x
    sta portal_bound+1
    lda portal_plane
    and #1
    bne upper
    sec
    lda portal_absolute,y
    sbc portal_bound
    sta m_value
    lda portal_absolute+1,y
    sbc portal_bound+1
    sta m_value+1
    rts
upper:
    sec
    lda portal_bound
    sbc portal_absolute,y
    sta m_value
    lda portal_bound+1
    sbc portal_absolute+1,y
    sta m_value+1
    rts
diagonal:
    ldx portal_endpoint
    clc
    lda portal_absolute,x
    adc portal_absolute+4,x
    sta m_value
    lda portal_absolute+1,x
    adc portal_absolute+5,x
    sta m_value+1
    ldx portal_cell
    sec
    lda portal_diagonal_lo,x
    sbc m_value
    sta m_value
    lda portal_diagonal_hi,x
    sbc m_value+1
    sta m_value+1
    rts
.endproc

; Clip one cell, returning carry if it has a nonempty inclusive interval.
.proc portal_clip_cell
    ; A closed far door disconnects room2 from the hall/first-room component.
    ; This exact geometry rule also applies when the coarse room filter is
    ; disabled for verification. Gate-plane boundary edges remain in the
    ; near cell and draw from either side.
    lda door_open
    bne gate_ready
    lda portal_side
    cmp #2
    beq far_component
    lda portal_cell
    cmp #2
    jeq rejected
    bne gate_ready
far_component:
    lda portal_cell
    cmp #2
    jne rejected
gate_ready:
    ldx portal_cell
    lda portal_codes_a,x
    and portal_codes_b,x
    jne rejected
    lda portal_codes_a,x
    ora portal_codes_b,x
    sta portal_union_code
    lda #0
    sta portal_low
    sta portal_low+1
    sta portal_plane
    lda #$ff
    sta portal_high
    sta portal_high+1
    lda #1
    sta portal_mask
bound:
    lda portal_union_code
    and portal_mask
    beq next_bound
    lda #0
    sta portal_endpoint
    jsr portal_bound_distance
    jsr portal_sign_extend_d0
    lda #6
    sta portal_endpoint
    jsr portal_bound_distance
    jsr portal_sign_extend_d1
    jsr portal_clip_plane
    jcc rejected
next_bound:
    asl portal_mask
    inc portal_plane
    lda portal_plane
    ldx portal_cell
    cmp portal_plane_count,x
    bne bound
    lda portal_side
    cmp portal_cell
    jeq accepted
    ; The other cell must be seen through the aperture. Evaluate one plane
    ; at a time; an edge hidden behind a jamb needs no later cone planes.
    ; Each original vertex/plane result remains cached for following edges.
    lda #0
    sta portal_plane
cone:
    lda s_ea
    sta o_vertex
    jsr portal_cone_distance
    .repeat 4,I
        lda portal_temp+I
        sta portal_d0+I
    .endrepeat
    lda s_eb
    sta o_vertex
    jsr portal_cone_distance
    .repeat 4,I
        lda portal_temp+I
        sta portal_d1+I
    .endrepeat
    jsr portal_clip_plane
    bcc rejected
    inc portal_plane
    lda portal_plane
    cmp #2
    bne last_plane
    ; Skip a vertical plane only with a geometric certificate. EyeY32/40
    ; lies inside both apertures. If both endpoints are at/above the chosen
    ; bottom (0 or8), their whole sightline also stays above it. Hall floor0
    ; seen from the raised room fails this proof and gets exact step clipping.
    ldx portal_cell
    lda portal_bottom,x
    sta portal_bound
    .repeat 2,I
        lda portal_absolute+3+I*6
        bmi bottom_needed
        bne :+
        lda portal_absolute+2+I*6
        cmp portal_bound
        bcc bottom_needed
:
    .endrepeat
    lda #3
    sta portal_plane
    jmp top_test
bottom_needed:
    jmp cone
last_plane:
    cmp #3
    bne all_planes
top_test:
    ; Tops48 match at both doors. Two original endpoints <=48 prove that
    ; plane redundant; room0 ceiling64 and room2 ceiling56 use the exact path.
    .repeat 2,I
        lda portal_absolute+3+I*6
        bmi :+
        cmp #3
        bcc :+
        bne top_needed
        lda portal_absolute+2+I*6
        bne top_needed
:
    .endrepeat
    jmp accepted
top_needed:
    lda #3
    sta portal_plane
    jmp cone
all_planes:
    cmp #4
    jne cone
accepted:
    sec
    rts
rejected:
    clc
    rts
.endproc

.proc portal_sign_extend_d0
    lda m_value
    sta portal_d0
    lda m_value+1
    sta portal_d0+1
    lda #0
    bit m_value+1
    bpl :+
    lda #$ff
:
    sta portal_d0+2
    sta portal_d0+3
    rts
.endproc
.proc portal_sign_extend_d1
    lda m_value
    sta portal_d1
    lda m_value+1
    sta portal_d1+1
    lda #0
    bit m_value+1
    bpl :+
    lda #$ff
:
    sta portal_d1+2
    sta portal_d1+3
    rts
.endproc

; Intersect the active interval with d(t)>=0. Distances are signed32 and
; crossing fractions keep all32 numerator/denominator bits before Q16 divide.
.proc portal_clip_plane
    lda portal_d0+3
    and #$80
    sta portal_outside0
    eor portal_d1+3
    bmi crossing
    lda portal_outside0
    jne rejected
    sec
    rts
crossing:
    lda portal_outside0
    beq first_positive
    sec
    .repeat 4,I
        lda #0
        sbc portal_d0+I
        sta portal_d0+I
    .endrepeat
first_positive:
    lda portal_d1+3
    bpl second_positive
    sec
    .repeat 4,I
        lda #0
        sbc portal_d1+I
        sta portal_d1+I
    .endrepeat
second_positive:
    clc
    .repeat 4,I
        lda portal_d0+I
        sta o_num+I
        adc portal_d1+I
        sta o_den+I
    .endrepeat
    jsr oc_fraction
    lda portal_outside0
    beq exit
    lda o_ratio+1
    cmp portal_low+1
    bcc interval
    bne set_low
    lda o_ratio
    cmp portal_low
    bcc interval
set_low:
    lda o_ratio
    sta portal_low
    lda o_ratio+1
    sta portal_low+1
    jmp interval
exit:
    lda o_ratio+1
    cmp portal_high+1
    bcc set_high
    bne interval
    lda o_ratio
    cmp portal_high
    bcs interval
set_high:
    lda o_ratio
    sta portal_high
    lda o_ratio+1
    sta portal_high+1
interval:
    lda portal_low+1
    cmp portal_high+1
    bcc accepted
    bne rejected
    lda portal_low
    cmp portal_high
    bcc accepted
    bne rejected
accepted:
    sec
    rts
rejected:
    clc
    rts
.endproc

.proc portal_cone_pointer
    ldx portal_plane
    lda portal_cone_base_lo,x
    sta o_ptr
    lda portal_cone_base_hi,x
    sta o_ptr+1
    rts
.endproc

; Add the carry from vertex*4 to the plane pointer and return low in Y.
; The128-vertex limit means only one additional page is possible. Callers
; explicitly establish arithmetic carry after this address calculation.
.proc portal_vertex_offset
    lda o_vertex
    asl
    asl
    tay
    bcc done
    inc o_ptr+1
done:
    rts
.endproc

.proc portal_cone_distance
    ; Input o_vertex and portal_plane. Output signed32 portal_temp, retaining
    ; portal_plane and all edge/camera state. Independent cache-valid bits
    ; ensure a skipped plane is never mistaken for an evaluated distance.
    ldx o_vertex
    lda portal_cone_tag,x
    cmp portal_cell
    beq target_ready
    lda portal_cell
    sta portal_cone_tag,x
    lda portal_valid,x
    and #1
    sta portal_valid,x
target_ready:
    ldy portal_plane
    lda portal_valid,x
    and portal_cone_valid_bit,y
    jne cached
    lda portal_valid,x
    ora portal_cone_valid_bit,y
    sta portal_valid,x
    jsr oc_world_vertex
    ; The two jamb planes share their X term with opposite signs. If the
    ; left distance is cached, derive the right exactly instead of doing
    ; another pair of signed multiplies. Keep the raw path for out-of-order
    ; plane requests and maintain each plane's own valid bit.
    lda portal_plane
    cmp #1
    bne multiply
    ldx portal_cell
    lda portal_same_jamb,x
    beq multiply
    ldx o_vertex
    lda portal_valid,x
    and #2
    beq multiply
    jmp portal_right_from_left
multiply:
    lda portal_cell
    asl
    asl
    asl
    sta portal_coeff_offset
    lda portal_plane
    asl
    clc
    adc portal_coeff_offset
    tax
    lda portal_cone_a,x
    sta m_coeff
    lda portal_cone_a+1,x
    sta m_coeff+1
    lda portal_plane
    and #2
    tay                         ; planes0/1 use X;2/3 use Y
    lda (o_world_ptr),y
    sta m_value
    iny
    lda (o_world_ptr),y
    sta m_value+1
    jsr oc_multiply
    .repeat 4,I
        lda m_product+I
        sta portal_temp+I
    .endrepeat
    lda portal_plane
    asl
    clc
    adc portal_coeff_offset
    tax
    lda portal_cone_b,x
    sta m_coeff
    lda portal_cone_b+1,x
    sta m_coeff+1
    ldy #4
    lda (o_world_ptr),y
    sta m_value
    iny
    lda (o_world_ptr),y
    sta m_value+1
    jsr oc_multiply
    jsr portal_cone_pointer
    jsr portal_vertex_offset
    clc
    .repeat 4,I
        lda m_product+I
        adc portal_temp+I
        sta (o_ptr),y
        sta portal_temp+I
        iny
    .endrepeat
    rts
cached:
    jsr portal_cone_pointer
    jsr portal_vertex_offset
    .repeat 4,I
        lda (o_ptr),y
        sta portal_temp+I
        iny
    .endrepeat
    rts
.endproc

; For the fixed X64..96 doorway, dLeft+dRight=(32*16)*W, where W is
; camera-relative world Z in Q4 (negated when looking out of the corridor).
; Both sides below retain all signed32 bits. Use the actual rounded vertex
; world cache, including billboard displacement, never its camera depth/root.
; Input: portal_plane=1, left cache valid, o_world_ptr for o_vertex.
.proc portal_right_from_left
    ; Signed16 Z <<9: arrange bytes and shift only once, then sign extend.
    ldy #4
    lda (o_world_ptr),y
    asl
    sta portal_temp+1
    iny
    lda (o_world_ptr),y
    rol
    sta portal_temp+2
    lda #0
    sta portal_temp
    bcc positive_z
    lda #$ff
positive_z:
    sta portal_temp+3
    ldx portal_cell
    lda portal_direction,x
    beq subtract_left
    sec
    .repeat 4,I
        lda #0
        sbc portal_temp+I
        sta portal_temp+I
    .endrepeat
subtract_left:
    lda #<portal_cone_distances
    sta o_ptr
    lda #>portal_cone_distances
    sta o_ptr+1
    jsr portal_vertex_offset
    sec
    .repeat 4,I
        lda portal_temp+I
        sbc (o_ptr),y
        sta portal_temp+I
        iny
    .endrepeat
    jsr portal_cone_pointer
    jsr portal_vertex_offset
    .repeat 4,I
        lda portal_temp+I
        sta (o_ptr),y
        iny
    .endrepeat
    rts
.endproc

.segment "BANKDATA"
; Plane order: Zmin,Zmax,Xmin,Xmax,Ymin,Ymax, followed by a room chamfer.
portal_bound_axis: .byte 4,4,0,0,2,2
portal_bound_offset: .byte 0,6,12
portal_plane_count: .byte 7,6,7
portal_diagonal_lo: .byte <(288*16),0,<(368*16)
portal_diagonal_hi: .byte >(288*16),0,>(368*16)
portal_bound_lo: .byte <(16*16),<(128*16),<(16*16),<(176*16),0,<(64*16)
                 .byte <(128*16),<(176*16),<(64*16),<(96*16),0,<(48*16)
                 .byte <(176*16),<(240*16),<(48*16),<(144*16),<(8*16),<(56*16)
portal_bound_hi: .byte >(16*16),>(128*16),>(16*16),>(176*16),0,>(64*16)
                 .byte >(128*16),>(176*16),>(64*16),>(96*16),0,>(48*16)
                 .byte >(176*16),>(240*16),>(48*16),>(144*16),>(8*16),>(56*16)
portal_cone_base_lo:
.repeat 4,I
    .byte <(portal_cone_distances+I*SCENE_VERTEX_COUNT*4)
.endrepeat
portal_cone_base_hi:
.repeat 4,I
    .byte >(portal_cone_distances+I*SCENE_VERTEX_COUNT*4)
.endrepeat
portal_cone_valid_bit: .byte 2,4,8,16
.segment "CODE"
