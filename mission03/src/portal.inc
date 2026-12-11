; Visibility through four axis-aligned openings joining five convex cells.
; The original Z branch retains two chamfered rooms; the X branch is rectangular.
; Each visible source interval is clipped to its actual cell, and the remote
; interval is additionally clipped to the four eye/aperture half-spaces.
; Returned intervals use the ORIGINAL edge parameter, allowing later box
; occlusion to subtract its shadow interval without reclassifying vertices.
;
; Public: portal_prepare once after camera/world-cache setup; portal_clip_edge
; consumes s_ea/s_eb and returns portal_count (0..5), portal_lo/hi slots at 0..8.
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
portal_lo: .res 10
portal_hi: .res 10
portal_side: .res 1                 ; entry, CPU hall/room, card hall/room
portal_door_distance: .res 2        ; abs(128-eyeZ), Q4
portal_door2_distance: .res 2       ; abs(176-eyeZ), Q4
portal_test_count: .res 1
portal_rejected_count: .res 1
portal_partial_count: .res 1
portal_valid: .res SCENE_VERTEX_COUNT ; bit0 cell codes; cone validity is slot-local
portal_room_codes: .res SCENE_VERTEX_COUNT
portal_corridor_codes: .res SCENE_VERTEX_COUNT
portal_room2_codes: .res SCENE_VERTEX_COUNT
portal_sidehall_codes: .res SCENE_VERTEX_COUNT
portal_cardroom_codes: .res SCENE_VERTEX_COUNT
; Portal paths may contain several apertures. Keep (vertex, aperture) keys so
; the second opening does not discard the first opening's shared-edge work.
PORTAL_CACHE_SLOTS = 64
portal_cone_tag: .res PORTAL_CACHE_SLOTS ; complete vertex index, never truncated
portal_cone_aperture_tag: .res PORTAL_CACHE_SLOTS
portal_cone_valid: .res PORTAL_CACHE_SLOTS
portal_cone_distances: .res 4*PORTAL_CACHE_SLOTS*4
portal_cache_slot: .res 1
portal_cone_a: .res 32             ; signed Q4 coefficient for relative X/Y
portal_cone_b: .res 32             ; signed Q4 coefficient for relative Z
portal_absolute: .res 12         ; absolute world xyz endpoints, signed Q4
portal_codes_a: .res 5           ; one outcode per convex cell
portal_codes_b: .res 5
portal_endpoint: .res 1          ; endpoint byte offset 0/6
portal_cell: .res 1              ; current target cell 0..4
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
portal_direction: .res 4
portal_same_jamb: .res 4
portal_bottom: .res 4             ; selected aperture bottom, low Q4 byte (0/$80)

portal_aperture: .res 1
portal_path: .res 1
portal_candidate_cells: .res 1
portal_tangent_camera: .res 2
portal_normal_camera: .res 2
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
    ldx #PORTAL_CACHE_SLOTS-1
clear_cones:
    sta portal_cone_valid,x
    dex
    bpl clear_cones
    ; The two branches have disjoint normal slabs. Exact seams belong to a
    ; corridor; zero-distance cones still retain the adjacent cell boundary.
    lda s_camera_z+1
    cmp #8
    bcc lower_z
    cmp #11
    bcc old_hall
    bne equipment
    lda s_camera_z
    beq old_hall
equipment:
    lda #2
    bne classified
old_hall:
    lda #1
    bne classified
lower_z:
    lda s_camera_x+1
    cmp #8
    bcs side_branch
    lda #0
    beq classified
side_branch:
    cmp #11
    bcc side_hall
    bne card_room
    lda s_camera_x
    beq side_hall
card_room:
    lda #4
    bne classified
side_hall:
    lda #3
classified:
    sta portal_side
    lda #0
    sta portal_aperture
aperture:
    jsr portal_prepare_cell
    inc portal_aperture
    lda portal_aperture
    cmp #4
    jne aperture
    rts
.endproc

; Intersect angular aperture ranges before edge drawing. For two parallel
; equal-width doors, each side chooses its tighter near/far half-space.
; Off-axis views must not use the farther aperture alone.
.proc portal_prepare_cell
    ; Four independent aperture cones. A target's tree path intersects all
    ; required cones, including perpendicular X/Z openings, without assuming
    ; that one far opening encloses the nearer aperture.
    ldy portal_aperture
    ldx portal_normal_axis,y
    lda s_camera_x,x
    sta portal_normal_camera
    lda s_camera_x+1,x
    sta portal_normal_camera+1
    ldx portal_tangent_axis,y
    lda s_camera_x,x
    sta portal_tangent_camera
    lda s_camera_x+1,x
    sta portal_tangent_camera+1
    lda portal_bottom_table,y
    sta portal_bottom,y
    lda #1
    sta portal_same_jamb,y
    ldx portal_side
    lda portal_root_path,x
    and portal_bits,y
    beq forward
    lda #$ff
forward:
    sta portal_direction,y
    sec
    lda #0
    sbc portal_normal_camera
    sta portal_near
    lda portal_coordinate_hi,y
    sbc portal_normal_camera+1
    sta portal_near+1
    bmi negative_distance
    ora portal_near
    beq positive             ; Exact plane uses the topological side.
    lda #0
    sta portal_direction,y
    beq positive
negative_distance:
    lda #$ff
    sta portal_direction,y
    sec
    lda #0
    sbc portal_near
    sta portal_near
    lda #0
    sbc portal_near+1
    sta portal_near+1
positive:
    cpy #2
    bcs coefficients
    tya
    asl
    tax
    lda portal_near
    sta portal_door_distance,x
    lda portal_near+1
    sta portal_door_distance+1,x
coefficients:
    tya
    asl
    asl
    asl
    tax
    lda portal_near
    sta portal_cone_a,x
    sta portal_cone_a+4,x
    lda portal_near+1
    sta portal_cone_a+1,x
    sta portal_cone_a+5,x
    sec
    lda #0
    sbc portal_near
    sta portal_cone_a+2,x
    sta portal_cone_a+6,x
    lda #0
    sbc portal_near+1
    sta portal_cone_a+3,x
    sta portal_cone_a+7,x
    lda portal_tangent_camera
    sta portal_cone_b,x
    sec
    lda portal_tangent_camera+1
    sbc #4                 ; tangent minimum64 in Q4
    sta portal_cone_b+1,x
    sec
    lda #0
    sbc portal_tangent_camera
    sta portal_cone_b+2,x
    lda #6                 ; tangent maximum96 in Q4
    sbc portal_tangent_camera+1
    sta portal_cone_b+3,x
    sec
    lda s_camera_y
    sbc portal_bottom,y
    sta portal_cone_b+4,x
    lda s_camera_y+1
    sbc #0
    sta portal_cone_b+5,x
    sec
    lda #0
    sbc s_camera_y
    sta portal_cone_b+6,x
    lda #3                 ; all aperture tops48
    sbc s_camera_y+1
    sta portal_cone_b+7,x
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

; The original Z-only whole-actor rejection cannot prove mixed-axis paths.
; Coarse owner-cell/frustum rejection still runs before transforms; surviving
; actor limbs use the exact finite-cell and aperture kernel below.
.proc portal_actor_visible
    sec
    rts
.endproc

.proc portal_clip_edge
    ldx portal_side
    lda portal_potential_cells,x
    sta portal_candidate_cells
start:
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
    ldx portal_cell
    lda portal_cell_bits,x
    and portal_candidate_cells
    beq next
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
    cmp #5
    bne cell
    lda portal_count
    jeq hidden
    cmp #1
    jeq classify
    ; At most five source intervals: bounded ascending sort.
    sec
    sbc #1
    sta portal_endpoint
    asl
    sta portal_slot
sort_pass:
    ldx #0
sort_pair:
    jsr portal_sort_pair
    inx
    inx
    cpx portal_slot
    bcc sort_pair
    dec portal_endpoint
    bne sort_pass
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
; The renderer supplies a generated conservative owner set. The public
; geometric kernel keeps all possible cells for arbitrary endpoint tests.
.proc portal_clip_edge_owned
    ldx scene_edge_index
    lda scene_edge_rooms,x
    ldx portal_side
    and portal_potential_cells,x
    sta portal_candidate_cells
    jmp portal_clip_edge::start
.endproc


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
    lda scene_portal_room_code,x
    cmp #$ff
    beq dynamic_codes
    sta portal_room_codes,x
    lda scene_portal_corridor_code,x
    sta portal_corridor_codes,x
    lda scene_portal_room2_code,x
    sta portal_room2_codes,x
    lda scene_portal_sidehall_code,x
    sta portal_sidehall_codes,x
    lda scene_portal_cardroom_code,x
    sta portal_cardroom_codes,x
    jmp codes
dynamic_codes:
    lda #0
    sta portal_cell
build:
    jsr portal_cell_code
    ldx portal_cell
    lda portal_code_base_lo,x
    sta o_ptr
    lda portal_code_base_hi,x
    sta o_ptr+1
    ldy o_vertex
    lda portal_code
    sta (o_ptr),y
    inc portal_cell
    lda portal_cell
    cmp #5
    bne build
codes:
    ldx o_vertex
    lda portal_endpoint
    bne second
    .repeat 5,I
        lda portal_room_codes+I*SCENE_VERTEX_COUNT,x
        sta portal_codes_a+I
    .endrepeat
    rts
second:
    .repeat 5,I
        lda portal_room_codes+I*SCENE_VERTEX_COUNT,x
        sta portal_codes_b+I
    .endrepeat
    rts
.endproc

; Outcode bits correspond to the six closed cell planes, plus bit64 for
; the room-specific diagonal wall (X+Z<=240 or368). Distances here need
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
    ; The independent X176 airlock disconnects cell4 from every other cell.
    ; Boundaries shared with cell3 remain available from the near side.
    lda side_door_open
    bne side_gate_ready
    lda portal_side
    cmp #4
    beq card_component
    lda portal_cell
    cmp #4
    jeq rejected
    bne side_gate_ready
card_component:
    lda portal_cell
    cmp #4
    jne rejected
side_gate_ready:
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
    ldx portal_side
    lda portal_root_path,x
    ldx portal_cell
    eor portal_root_path,x
    sta portal_path
    jeq accepted
    lda #0
    sta portal_aperture
aperture:
    ldx portal_aperture
    lda portal_bits,x
    and portal_path
    jeq next_aperture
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
    jcc rejected
    inc portal_plane
    lda portal_plane
    cmp #2
    bne last_plane
    ; EyeY32/40 lies inside every aperture. If both original endpoints are
    ; above its bottom, every retained point and its sightline are too.
    ; The raised-door bottom8 still clips a hall floor at Y0 exactly.
    ldx portal_aperture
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
    ; All aperture tops are Y48. Room ceilings above48 retain exact clipping.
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
    jmp next_aperture
top_needed:
    lda #3
    sta portal_plane
    jmp cone
all_planes:
    cmp #4
    jne cone
next_aperture:
    inc portal_aperture
    lda portal_aperture
    cmp #4
    jne aperture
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

; Each plane has64 signed32 slots. The four-byte item cannot cross a
; slot page; indirect indexed addressing handles the plane base's low byte.
.proc portal_vertex_offset
    lda portal_cache_slot
    asl
    asl
    tay
    rts
.endproc

.proc portal_cone_distance
    ; Input o_vertex and portal_plane. Output signed32 portal_temp, retaining
    ; portal_plane and all edge/camera state. Independent cache-valid bits
    ; ensure a skipped plane is never mistaken for an evaluated distance.
    ldx portal_aperture
    lda portal_aperture_hash,x
    eor o_vertex
    and #PORTAL_CACHE_SLOTS-1
    tax
    stx portal_cache_slot
    lda portal_cone_tag,x
    cmp o_vertex
    bne replace
    lda portal_cone_aperture_tag,x
    cmp portal_aperture
    beq target_ready
replace:
    lda o_vertex
    sta portal_cone_tag,x
    lda portal_aperture
    sta portal_cone_aperture_tag,x
    lda #0
    sta portal_cone_valid,x
 target_ready:
    ldy portal_plane
    lda portal_cone_valid,x
    and portal_cone_valid_bit,y
    jne cached
calculate:
    lda portal_cone_valid,x
    ora portal_cone_valid_bit,y
    sta portal_cone_valid,x
    jsr oc_world_vertex
    ; The two jamb planes share their X term with opposite signs. If the
    ; left distance is cached, derive the right exactly instead of doing
    ; another pair of signed multiplies. Keep the raw path for out-of-order
    ; plane requests and maintain each plane's own valid bit.
    lda portal_plane
    cmp #1
    bne multiply
    ldx portal_aperture
    lda portal_same_jamb,x
    beq multiply
    ldx portal_cache_slot
    lda portal_cone_valid,x
    and #2
    beq multiply
    jmp portal_right_from_left
multiply:
    lda portal_aperture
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
    cmp #2
    bcs vertical_axis
    ldy portal_aperture
    lda portal_tangent_world_axis,y
    tay
    jmp axis_ready
vertical_axis:
    ldy #2
axis_ready:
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
    ldy portal_aperture
    lda portal_normal_world_axis,y
    tay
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
    ldy portal_aperture
    lda portal_normal_world_axis,y
    tay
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
    ldx portal_aperture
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
portal_bound_offset: .byte 0,6,12,18,24
portal_plane_count: .byte 7,6,7,6,6
portal_diagonal_lo: .byte <(240*16),0,<(368*16),0,0
portal_diagonal_hi: .byte >(240*16),0,>(368*16),0,0
portal_bound_lo: .byte <(16*16),<(128*16),<(16*16),<(128*16),0,<(64*16)
                 .byte <(128*16),<(176*16),<(64*16),<(96*16),0,<(48*16)
                 .byte <(176*16),<(240*16),<(48*16),<(144*16),<(8*16),<(56*16)
                 .byte <(64*16),<(96*16),<(128*16),<(176*16),0,<(48*16)
                 .byte <(48*16),<(112*16),<(176*16),<(240*16),0,<(48*16)
portal_bound_hi: .byte >(16*16),>(128*16),>(16*16),>(128*16),0,>(64*16)
                 .byte >(128*16),>(176*16),>(64*16),>(96*16),0,>(48*16)
                 .byte >(176*16),>(240*16),>(48*16),>(144*16),>(8*16),>(56*16)
                 .byte >(64*16),>(96*16),>(128*16),>(176*16),0,>(48*16)
                 .byte >(48*16),>(112*16),>(176*16),>(240*16),0,>(48*16)
portal_cone_base_lo:
.repeat 4,I
    .byte <(portal_cone_distances+I*PORTAL_CACHE_SLOTS*4)
.endrepeat
portal_cone_base_hi:
.repeat 4,I
    .byte >(portal_cone_distances+I*PORTAL_CACHE_SLOTS*4)
.endrepeat
; Hash spreads neighboring aperture keys across the64 slots. Full tags make
; a collision a recomputation only, never an approximation or stale result.
portal_aperture_hash: .byte 0,17,34,51
portal_cone_valid_bit: .byte 2,4,8,16
.export PORTAL_CACHE_SLOTS,portal_cache_hit,portal_cache_miss,portal_cache_replace
portal_cache_hit = portal_cone_distance::cached
portal_cache_miss = portal_cone_distance::calculate
portal_cache_replace = portal_cone_distance::replace
; The perpendicular branches cannot see around both corners: a ray from
; Z128/X<=96 to X128/Z<=96 has dz/dx<=-1 and misses X176/Z>=64.
portal_potential_cells: .byte 31,15,15,31,25
portal_cell_bits: .byte 1,2,4,8,16
portal_root_path: .byte 0,1,3,4,12
portal_bits: .byte 1,2,4,8
portal_coordinate_hi: .byte 8,11,8,11
portal_normal_axis: .byte 2,2,0,0
portal_tangent_axis: .byte 0,0,2,2
portal_normal_world_axis: .byte 4,4,0,0
portal_tangent_world_axis: .byte 0,0,4,4
portal_bottom_table: .byte 0,128,0,0
portal_code_base_lo:
.repeat 5,I
 .byte <(portal_room_codes+I*SCENE_VERTEX_COUNT)
.endrepeat
portal_code_base_hi:
.repeat 5,I
 .byte >(portal_room_codes+I*SCENE_VERTEX_COUNT)
.endrepeat
.segment "CODE"
