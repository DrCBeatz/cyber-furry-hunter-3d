; Finite horizontal shot/surface query. Inputs are the accepted DISPLAYED
; shot snapshot, never the current producer camera/door. Called only after
; combat_fire returned miss/blocked. All scratch aliases are combat scratch;
; neither actor/projectile state nor the shot inputs are changed.
;
; Walls are finite X/Z/X+Z planes. Solve the nearest positive intersection
; using the direction's major component as distance: its displacement stays
; within unsigned Q8.8 across these maps, including diagonal >255-unit rays.
; Positive32/16 division retains 1/256-world tangent precision; the normal
; coordinate is placed exactly on its plane. Endpoints are inclusive, so an
; exact doorway-jamb ray hits the wall rather than sliding through the edge.
;
; C=1 and spark_surface!=0 on hit. Low2bits:1 X,2 Z,3 X+Z; bit2 indicates
; positive-facing interior, bit4 main door, bit5 side door. Low racks are
; below eye32/40 and are intentionally not surfaces for this horizontal shot.
rt_index=c_fire_index
rt_kind=c_axis
rt_den=c_portal_sum
rt_best=c_best_depth
rt_distance=c_best_lateral
rt_position=c_endpoint
rt_signs=c_endpoint+4
rt_major=c_endpoint+5
rt_abs_direction=c_norm
rt_plane_sign=c_endpoint+6
rt_surface=c_endpoint+7
rt_steps=c_door_index

.segment "SPARKCODE"
.proc railgun_trace
    lda #0
    sta spark_surface
    sta rt_signs
    lda #$ff
    sta rt_best
    sta rt_best+1
    lda #PLAYER_EYE_ABOVE_FLOOR
    ldx shot_z+1
    cpx #ROOM2_STEP_Z
    bcc :+
    lda #(PLAYER_EYE_ABOVE_FLOOR+ROOM2_FLOOR)
:
    sta spark_height
    ldx shot_yaw
    ldy #0
load_direction:
    lda scene_sin_lo,x
    sta c_sin,y
    sta rt_abs_direction,y
    lda scene_sin_hi,x
    sta c_sin+1,y
    sta rt_abs_direction+1,y
    bpl positive
    lda rt_signs
    ora sign_bits,y
    sta rt_signs
    sec
    lda #0
    sbc rt_abs_direction,y
    sta rt_abs_direction,y
    lda #0
    sbc rt_abs_direction+1,y
    sta rt_abs_direction+1,y
positive:
    txa
    clc
    adc #64
    tax
    iny
    iny
    cpy #4
    bcc load_direction
    ldx #0
    lda rt_abs_direction+1
    cmp rt_abs_direction+3
    bcc z_major
    bne major_ready
    lda rt_abs_direction
    cmp rt_abs_direction+2
    bcs major_ready
z_major:
    ldx #2
major_ready:
    stx rt_major
    lda #0
    sta rt_index
next_wall:
    ldx rt_index
    lda wall_surface,x
    sta rt_surface
    and #$10
    beq side_gate
    lda shot_door_open
    jne advance
side_gate:
.if ::MISSION_ID >= 2
    lda rt_surface
    and #$20
    beq geometry
    lda shot_side_door_open
    jne advance
.endif
geometry:
    lda rt_surface
    and #3
    sta rt_kind
    ; Signed plane displacement and direction normal. Plane is integer world
    ; coordinate; shot is Q8.8. Diagonal summation retains a seventeenth bit.
    lda #0
    sta c_value
    sta c_value+3
    lda wall_plane_lo,x
    sta c_value+1
    lda wall_plane_hi,x
    sta c_value+2
    lda #0
    sta rt_den
    sta rt_den+1
    ldy #0
    lda rt_kind
    cmp #2
    bne subtract_axis
    ldy #2
subtract_axis:
    sec
    lda c_value
    sbc shot_x,y
    sta c_value
    lda c_value+1
    sbc shot_x+1,y
    sta c_value+1
    lda c_value+2
    sbc #0
    sta c_value+2
    lda c_value+3
    sbc #0
    sta c_value+3
    clc
    lda rt_den
    adc c_sin,y
    sta rt_den
    lda rt_den+1
    adc c_sin+1,y
    sta rt_den+1
    iny
    iny
    lda rt_kind
    cmp #3
    bne sign_check
    cpy #4
    bcc subtract_axis
sign_check:
    ; From an interior source, the first solid boundary must be an exiting
    ; face. Skip static back faces before either expensive multiply/divide.
    ; Doors are two-sided; exact jamb endpoints remain in the finite tests.
    lda rt_surface
    and #$30
    bne face_ready
    lda rt_surface
    .repeat 5
        asl                       ; Interior-positive bit2 becomes sign bit7.
    .endrepeat
    eor rt_den+1
    jmi advance
face_ready:
    lda c_value+3
    sta rt_plane_sign
    eor rt_den+1
    jmi advance
    lda rt_den
    ora rt_den+1
    jeq advance
    lda rt_plane_sign
    bpl absolute_ready
    sec
    ldy #$fc
negate_delta:
    lda #0
    sbc c_value+4-$100,y
    sta c_value+4-$100,y
    iny
    bne negate_delta
    sec
    lda #0
    sbc rt_den
    sta rt_den
    lda #0
    sbc rt_den+1
    sta rt_den+1
absolute_ready:
    ldx rt_major
    lda rt_abs_direction,x
    sta c_coeff
    lda rt_abs_direction+1,x
    sta c_coeff+1
    jsr c_unsigned_multiply
    jsr rt_divide
    jcc advance
    lda c_product
    ora c_product+1
    jeq advance
    lda c_product+1
    cmp rt_best+1
    jcc closer
    jne advance
    lda c_product
    cmp rt_best
    jcs advance
closer:
    lda c_product
    sta rt_distance
    lda c_product+1
    sta rt_distance+1
    ; Add signed major displacement; reject unsigned map overflow.
    ldy rt_major
    jsr coordinate
    jcc advance
    lda rt_kind
    cmp #3
    beq diagonal
    asl
    sec
    sbc #2                 ; X-plane=0, Z-plane=2.
    cmp rt_major
    beq primary_plane
    ; Minor-axis plane: its normal coordinate is exact, with the major
    ; coordinate already solved by the first multiply/divide.
    tay
    ldx rt_index
    lda #0
    sta rt_position,y
    lda wall_plane_lo,x
    sta rt_position+1,y
    jmp bounds
primary_plane:
    ; Major-axis plane: derive the tangent from the already exact distance.
    lda rt_distance
    sta c_value
    lda rt_distance+1
    sta c_value+1
    lda #0
    sta c_value+2
    sta c_value+3
    lda rt_major
    eor #2
    tax
    lda rt_abs_direction,x
    sta c_coeff
    lda rt_abs_direction+1,x
    sta c_coeff+1
    ldx rt_major
    lda rt_abs_direction,x
    sta rt_den
    lda rt_abs_direction+1,x
    sta rt_den+1
    jsr c_unsigned_multiply
    jsr rt_divide
    jcc advance
    lda rt_major
    eor #2
    tay
    jsr coordinate
    jcc advance
    jmp bounds
diagonal:
    ; Minor = plane - major, enforcing X+Z=plane exactly.
    lda rt_major
    tax
    eor #2
    tay
    sec
    lda #0
    sbc rt_position,x
    sta rt_position,y
    ldx rt_index
    lda wall_plane_lo,x
    ldx rt_major
    sbc rt_position+1,x
    sta rt_position+1,y
    ldx rt_index
    lda wall_plane_hi,x
    sbc #0
    jne advance
bounds:
    ldx rt_index
    ldy #0
    lda rt_kind
    cmp #1
    bne tangent_ready
    ldy #2
tangent_ready:
    lda rt_position+1,y
    cmp wall_min,x
    jcc advance
    cmp wall_max,x
    bcc accepted
    jne advance
    lda rt_position,y
    jne advance
accepted:
    lda rt_distance
    sta rt_best
    lda rt_distance+1
    sta rt_best+1
    ldy #3
save_position:
    lda rt_position,y
    sta spark_x,y
    dey
    bpl save_position
    lda rt_surface
    and #$30
    beq save_surface
    ; Door normal faces the shooting side: positive ray => negative normal.
    lda rt_plane_sign
    bpl save_surface
    lda rt_surface
    ora #4
    sta rt_surface
save_surface:
    lda rt_surface
    sta spark_surface
advance:
    inc rt_index
    lda rt_index
    cmp #WALL_COUNT
    jcc next_wall
    lda spark_surface
    cmp #1
    rts

; Add/subtract unsigned Q8.8 c_product[0:1] to shot axisY.
; Carry returns1 if the point remains inside unsigned16 world coordinates.
coordinate:
    lda rt_signs
    and sign_bits,y
    bne negative_coordinate
    clc
    lda shot_x,y
    adc c_product
    sta rt_position,y
    lda shot_x+1,y
    adc c_product+1
    sta rt_position+1,y
    bcs invalid_coordinate
    sec
    rts
negative_coordinate:
    sec
    lda shot_x,y
    sbc c_product
    sta rt_position,y
    lda shot_x+1,y
    sbc c_product+1
    sta rt_position+1,y
    rts
invalid_coordinate:
    clc
    rts
sign_bits:
    .byte 1,0,2
.endproc

; Unsigned32 product / unsigned16 rt_den -> unsigned16 product[0:1].
; Denominators <=8192, so shifting a proper remainder cannot overflow16bits.
; Overflowing quotient returns C=0 (intersection outside this bounded map).
.proc rt_divide
    lda c_product+3
    cmp rt_den+1
    bcc fits
    bne overflow
    lda c_product+2
    cmp rt_den
    bcs overflow
fits:
    ldx #16
next_bit:
    asl c_product
    rol c_product+1
    rol c_product+2
    rol c_product+3
    lda c_product+3
    cmp rt_den+1
    bcc no_subtract
    bne subtract
    lda c_product+2
    cmp rt_den
    bcc no_subtract
subtract:
    sec
    lda c_product+2
    sbc rt_den
    sta c_product+2
    lda c_product+3
    sbc rt_den+1
    sta c_product+3
    inc c_product
no_subtract:
    dex
    bne next_bit
    sec
    rts
overflow:
    clc
    rts
.endproc

; The table is the exact horizontal solid boundary of the generated convex
; cells at eye height. Tangential bounds are inclusive; no lintel/floor edge
; is mistaken for a wall. Door entries are skipped using the shot snapshot.
.segment "SPARKDATA"
.if ::MISSION_ID = 0
    .define WALL_SURFACES 6,1,2,2,5,1,5,6,6,1,3,2,5,18
    .define WALL_PLANES 16,176,128,128,16,112,80,176,176,144,368,240,48,176
    .define WALL_MINS 16,16,112,16,16,128,128,48,112,176,128,48,176,80
    .define WALL_MAXS 176,128,176,80,128,176,176,80,144,224,144,128,240,112
    WALL_COUNT=14
.elseif ::MISSION_ID = 1
    .define WALL_SURFACES 6,1,3,2,2,5,1,5,6,6,1,3,2,5,18
    .define WALL_PLANES 16,176,288,128,128,16,96,64,176,176,144,368,240,48,176
    .define WALL_MINS 16,16,160,96,16,16,128,128,48,96,176,128,48,176,64
    .define WALL_MAXS 176,112,176,160,64,128,176,176,64,144,224,144,128,240,96
    WALL_COUNT=15
.else
    .define WALL_SURFACES 6,1,1,3,2,2,5,1,5,6,2,5,5,6,1,2,6,6,1,3,2,5,18,33
    .define WALL_PLANES 16,128,128,240,128,128,16,96,64,64,96,176,176,48,240,112,176,176,144,368,240,48,176,176
    .define WALL_MINS 16,16,96,112,96,16,16,128,128,128,128,48,96,176,48,176,48,96,176,128,48,176,64,64
    .define WALL_MAXS 128,64,112,128,112,64,128,176,176,176,176,64,112,240,112,240,64,144,224,144,128,240,96,96
    WALL_COUNT=24
.endif
wall_surface: .byte WALL_SURFACES
wall_min: .byte WALL_MINS
wall_max: .byte WALL_MAXS
wall_plane_lo:
    .repeat WALL_COUNT,I
        .byte <(.mid(2*I,1,{WALL_PLANES}))
    .endrepeat
wall_plane_hi:
    .repeat WALL_COUNT,I
        .byte >(.mid(2*I,1,{WALL_PLANES}))
    .endrepeat
