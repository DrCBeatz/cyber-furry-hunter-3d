; Two moving wireframe targets: nearest eligible horizontal hitscan.
; Original implementation. No per-frame projectile, AI, or audio work here.
;
; Input shot_x/shot_z is the camera position of the displayed picture on which
; B was pressed (unsigned Q8.8); shot_yaw indexes the shared Q12 sine table.
; shot_actor_x/z is the actor root from THAT SAME DISPLAYED FRAME, copied by
; main before controls or actor_update. Never read the live producer actor.
; The target is a camera-facing band centred at that root, intersected at eye
; height32 below z176 or40 on the raised floor, from THAT SAME shot snapshot.
; Target roots stand on floor0/8; their inclusive body height is0..40/8..48.
; Half-width is max(4 world units, forward depth/16): the far target
; retains a four-pixel screen half-width at focal length64, so quantized turning
; cannot skip across its whole hit band. Its head/body spans that height. Cross
; and forward dot products retain all Q8.8*Q12 bits (world units *2^20).
;
; The candidate hit point must lie inside one of the five convex cells.
; Each crossed aperture is tested in its own X/Z plane. These use the AIM RAY,
; not the vector to the target centre. Thus a generous target band cannot bend
; a shot around a doorway corner. The horizontal shot passes above the low
; box: both eye heights exceed top24. Both also pass inside the step aperture
; y8..48. Rendering opacity never changes these collision rules.
;
; combat_fire returns A/combat_outcome: 1miss, 2blocked, 3hit, 4kill.
; The melee guard has three hit points and the armored core guard has five.
; A successful hit wakes
; the selected guard. Shot inputs, player camera, PPU and APU stay unchanged.
.setcpu "6502"
.macpack longbranch
.include "collision.inc"
.include "armored.inc"
.import scene_sin_lo,scene_sin_hi
.importzp figure_visible,figure2_visible
.import attack_awake,attack2_awake
.export arm_targeting,combat_fire,combat_probe,combat_target
.export shot_x,shot_z,shot_yaw,shot_actor_x,shot_actor_z,shot_actor2_x,shot_actor2_z
.export shot_door_open,shot_side_door_open
.export target_hp,target2_hp,combat_outcome,shot_count,hit_count,kill_count
.export combat_lateral,combat_depth
.export combat_eye_height
.export railgun_trace,spark_x,spark_z,spark_height,spark_surface
.export armored_health=ARMORED_HEALTH

TARGET_HP=3
TARGET_MIN_HALF_WIDTH=4
MIN_SHOT_DEPTH=4
BOX_TOP=24
DOOR_Z=128
DOOR_LEFT=HALL_LEFT
DOOR_RIGHT=HALL_RIGHT
.assert PLAYER_EYE_ABOVE_FLOOR>BOX_TOP,error,"Horizontal fire needs a ray/box test if the box reaches eye height"
.assert PLAYER_EYE_ABOVE_FLOOR>STEP_APERTURE_BOTTOM,error,"Lower eye must clear the raised doorstep"
.assert PLAYER_EYE_ABOVE_FLOOR+ROOM2_FLOOR<STEP_APERTURE_TOP,error,"Raised eye must pass below the lintel"
.assert TARGET_MIN_HALF_WIDTH=4,error,"Update the full-precision threshold comparison for a different band"
.assert MIN_SHOT_DEPTH=4,error,"Update the full-precision depth comparison for a different near limit"

.segment "BSS"
spark_x: .res 2
spark_z: .res 2
spark_height: .res 1
spark_surface: .res 1
shot_x: .res 2
shot_z: .res 2
shot_yaw: .res 1
shot_actor_x: .res 2
shot_actor_z: .res 2
shot_actor2_x: .res 2
shot_actor2_z: .res 2
shot_door_open: .res 1           ; Door state in the picture when B was pressed.
shot_side_door_open: .res 1      ; Independent side door in that same snapshot.
target_hp: .res 1
target2_hp: .res 1
combat_target: .res 1
c_target: .res 4
c_fire_index: .res 1
c_best_depth: .res 4
c_best_lateral: .res 4
c_any_blocked: .res 1
combat_outcome: .res 1
shot_count: .res 2
hit_count: .res 2
kill_count: .res 1
; Last attempted target's signed Q20 camera lateral/depth, for diagnostics.
combat_lateral: .res 4
combat_depth: .res 4
c_dx: .res 4
c_dz: .res 4
c_sin: .res 2
c_cos: .res 2
c_value: .res 4
c_coeff: .res 2
c_sign: .res 1
c_multiplicand: .res 6
c_multiplier: .res 2
c_product: .res 6
c_abs: .res 4
c_portal_z_product: .res 4
c_portal_sum: .res 4
c_norm: .res 4
c_endpoint: .res 12
c_axis: .res 1
c_source_axis: .res 1
c_endpoint_region: .res 1
c_door_index: .res 1
c_door_end: .res 1
c_portal_axis: .res 1 ; normal coordinate:0=X or2=Z
c_probe_index: .res 1
combat_eye_height: .res 1

.macro COMBAT_MUL value,coefficient
    .local copy_value
    ldy #$fc
copy_value:
    lda value+4-$100,y
    sta c_value+4-$100,y
    iny
    bne copy_value
    lda coefficient
    sta c_coeff
    lda coefficient+1
    sta c_coeff+1
    jsr c_multiply
.endmacro

.segment "CODE"
.proc arm_targeting
    lda #0
    sta spark_surface
    sta combat_outcome
    sta shot_count
    sta shot_count+1
    sta hit_count
    sta hit_count+1
    sta kill_count
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_1:
        sta combat_lateral+4-$100,y
        sta combat_depth+4-$100,y
    iny
    bne compact_bytes_1
    lda #TARGET_HP
    sta target_hp
    lda #ARMORED_HEALTH
    sta target2_hp
    lda #1
    sta figure_visible
    sta figure2_visible
    lda #$ff
    sta combat_target
    rts
.endproc

 ; One shot chooses the nearest eligible living target in the displayed
; snapshot. Equal depths favor actor0 deterministically. The probe is shared
; and never changes health, visibility or counters. No shot damages two actors.
.proc combat_fire
    inc shot_count
    bne :+
    inc shot_count+1
:
    lda #$ff
    sta combat_target
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_2:
        sta c_best_depth+4-$100,y
    iny
    bne compact_bytes_2
    lda #0
    sta c_fire_index
    sta c_any_blocked
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_3:
        sta combat_lateral+4-$100,y
        sta combat_depth+4-$100,y
    iny
    bne compact_bytes_3
next_actor:
    ldx c_fire_index
    lda target_hp,x
    beq next
    jsr combat_probe
    cmp #2
    bne eligible
    sta c_any_blocked
    jmp next
eligible:
    cmp #3
    bne next
    ; Both depths are positive; compare every fractional bit, high first.
    ldx #3
compare:
    lda combat_depth,x
    cmp c_best_depth,x
    bcc choose
    bne next
    dex
    bpl compare
    jmp next
choose:
    lda c_fire_index
    sta combat_target
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_4:
        lda combat_depth+4-$100,y
        sta c_best_depth+4-$100,y
        lda combat_lateral+4-$100,y
        sta c_best_lateral+4-$100,y
    iny
    bne compact_bytes_4
next:
    inc c_fire_index
    lda c_fire_index
    cmp #2
    bcc next_actor
    lda combat_target
    cmp #$ff
    beq no_target
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_5:
        lda c_best_depth+4-$100,y
        sta combat_depth+4-$100,y
        lda c_best_lateral+4-$100,y
        sta combat_lateral+4-$100,y
    iny
    bne compact_bytes_5
    inc hit_count
    bne :+
    inc hit_count+1
:
    ldx combat_target
    dec target_hp,x
    beq killed
    ; A surviving guard knows it was hit even outside its sight sensor.
    ; Keep its existing attack phase and publication token intact.
    lda #1
    cpx #0
    bne wake_second
    sta attack_awake
    jmp hit_result
wake_second:
    sta attack2_awake
hit_result:
    lda #3
    bne result
killed:
    inc kill_count
    lda #0
    cpx #0
    bne second_killed
    sta figure_visible
    beq kill_result
second_killed:
    sta figure2_visible
kill_result:
    lda #4
    bne result
no_target:
    lda c_any_blocked
    bne result
    lda #1
result:
    sta combat_outcome
    rts
.endproc

; X=actor index0/1. Uses the displayed root for that actor. Returns
; A/combat_outcome1miss,2blocked,3eligible and full-precision diagnostic depth.
.proc combat_probe
    stx c_probe_index
    txa
    asl
    asl
    tax
    .repeat 4,I
        lda shot_actor_x+I,x
        sta c_target+I
    .endrepeat
    lda #0
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_6:
        sta combat_lateral+4-$100,y
        sta combat_depth+4-$100,y
    iny
    bne compact_bytes_6
    lda #1
    sta combat_outcome
    jsr c_vertical_eligible
    jcc finish
    ldx shot_yaw
    lda scene_sin_lo,x
    sta c_sin
    lda scene_sin_hi,x
    sta c_sin+1
    txa
    clc
    adc #64
    tax
    lda scene_sin_lo,x
    sta c_cos
    lda scene_sin_hi,x
    sta c_cos+1
    sec
    lda c_target
    sbc shot_x
    sta c_dx
    lda c_target+1
    sbc shot_x+1
    sta c_dx+1
    lda #0
    sbc #0
    sta c_dx+2
    sta c_dx+3
    sec
    lda c_target+2
    sbc shot_z
    sta c_dz
    lda c_target+3
    sbc shot_z+1
    sta c_dz+1
    lda #0
    sbc #0
    sta c_dz+2
    sta c_dz+3

    ; Lateral = dx*cos - dz*sin. Keep its absolute value for the range-aware band.
    COMBAT_MUL c_dx,c_cos
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_7:
        lda c_product+4-$100,y
        sta combat_lateral+4-$100,y
    iny
    bne compact_bytes_7
    COMBAT_MUL c_dz,c_sin
    sec
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_8:
        lda combat_lateral+4-$100,y
        sbc c_product+4-$100,y
        sta combat_lateral+4-$100,y
        sta c_abs+4-$100,y
    iny
    bne compact_bytes_8
    lda c_abs+3
    bpl absolute_ready
    sec
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_9:
        lda #0
        sbc c_abs+4-$100,y
        sta c_abs+4-$100,y
    iny
    bne compact_bytes_9
absolute_ready:
    COMBAT_MUL c_dx,c_sin
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_10:
        lda c_product+4-$100,y
        sta combat_depth+4-$100,y
    iny
    bne compact_bytes_10
    COMBAT_MUL c_dz,c_cos
    clc
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_11:
        lda combat_depth+4-$100,y
        adc c_product+4-$100,y
        sta combat_depth+4-$100,y
    iny
    bne compact_bytes_11
    ; Positive forward depth >=4, in the same full-precision units.
    lda combat_depth+3
    jmi finish
    bne depth_valid
    lda combat_depth+2
    cmp #$40
    jcc finish
depth_valid:
    ; Near targets keep a four-world-unit band. Distant targets keep a
    ; four-pixel screen half-width: abs(lateral)*16 <= forward depth.
    ; Comparing against floor(depth/16) is exactly equivalent for the integer
    ; Q20 values and avoids left-shift overflow or a scene-specific far bound.
    lda c_abs+3
    bne distant_band
    lda c_abs+2
    cmp #$40
    jcc candidate
    bne distant_band
    lda c_abs+1
    ora c_abs
    jeq candidate
distant_band:
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_12:
        lda combat_depth+4-$100,y
        sta c_product+4-$100,y
    iny
    bne compact_bytes_12
    ldy #4
shift_band:
    lsr c_product+3
    ror c_product+2
    ror c_product+1
    ror c_product
    dey
    bne shift_band
    .repeat 4,I
        lda c_abs+3-I
        cmp c_product+3-I
        bcc candidate
        jne finish
    .endrepeat
candidate:
    jsr c_finite_walls
    jcc blocked
    ; Rank the five cells along the connected chain CPU/hall/entry/side/card.
    ; Every aperture between source and exact aim endpoint must be crossed.
    ldx #0
    lda shot_z+1
    cmp #128
    bcs z_source
    lda shot_x+1
    cmp #128
    bcc z_source
    ldx #3
    cmp #176
    bcc source_region
    inx
    bne source_region
z_source:
    lda shot_z+1
    cmp #128
    bcc source_region
    inx
    cmp #176
    bcc source_region
    inx
source_region:
    lda cell_rank,x
    ldy c_endpoint_region
    ldx cell_rank,y
    stx c_door_end
    cmp c_door_end
    jeq hit
    bcc range_ready
    pha
    lda c_door_end
    stx c_door_index
    pla
    sta c_door_end
    lda c_door_index
range_ready:
    sta c_door_index
next_door:
    ; The CPU aperture is the first link in ranked order and is locked.
    lda c_door_index
    beq cpu_panel
    cmp #3
    bne panel_clear
    lda shot_side_door_open
    jeq blocked
    jmp panel_clear
cpu_panel:
    lda shot_door_open
    jeq blocked
panel_clear:
    ldx #2
    lda c_door_index
    cmp #2
    bcc axis_ready
    ldx #0
axis_ready:
    stx c_portal_axis
    sec
    lda #0
    sbc shot_x,x
    sta c_dz
    ldy c_door_index
    lda door_planes,y
    sbc shot_x+1,x
    sta c_dz+1
    lda #0
    sbc #0
    sta c_dz+2
    sta c_dz+3
    ; delta along aperture normal times tangential direction.
    txa
    eor #2
    tax
    lda c_sin,x
    sta c_coeff
    lda c_sin+1,x
    sta c_coeff+1
    COMBAT_MUL c_dz,c_coeff
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_13:
        lda c_product+4-$100,y
        sta c_portal_z_product+4-$100,y
    iny
    bne compact_bytes_13
    lda #DOOR_LEFT
    jsr portal_value
    ; crossing>left iff nonzero numerator and normal direction share sign.
    lda c_portal_sum
    ora c_portal_sum+1
    ora c_portal_sum+2
    ora c_portal_sum+3
    jeq blocked
    ldx c_portal_axis
    lda c_portal_sum+3
    eor c_sin+1,x
    jmi blocked
    lda #DOOR_RIGHT
    jsr portal_value
    lda c_portal_sum
    ora c_portal_sum+1
    ora c_portal_sum+2
    ora c_portal_sum+3
    jeq blocked
    ldx c_portal_axis
    lda c_portal_sum+3
    eor c_sin+1,x
    jpl blocked
    inc c_door_index
    lda c_door_index
    cmp c_door_end
    jne next_door

hit:
    lda #3
    bne result
blocked:
    lda #2
result:
    sta combat_outcome
finish:
    lda combat_outcome
    rts

cell_rank:
    .byte 2,1,0,3,4
door_planes:
    .byte 176,128,128,176

; A=aperture tangential bound. N=(eyeT-bound)*dirN+(plane-eyeN)*dirT.
; N/dirN is crossingT-bound for either direction and either portal axis.
portal_value:
    sta c_dx+1
    lda c_portal_axis
    eor #2
    tax
    sec
    lda shot_x,x
    sbc #0
    sta c_dx
    lda shot_x+1,x
    sbc c_dx+1
    sta c_dx+1
    lda #0
    sbc #0
    sta c_dx+2
    sta c_dx+3
    ldx c_portal_axis
    lda c_sin,x
    sta c_coeff
    lda c_sin+1,x
    sta c_coeff+1
    COMBAT_MUL c_dx,c_coeff
    clc
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_14:
        lda c_product+4-$100,y
        adc c_portal_z_product+4-$100,y
        sta c_portal_sum+4-$100,y
    iny
    bne compact_bytes_14
    rts
.endproc

; The closest point on the aim ray to the actor lies at parameter D/N,
; D=dot(actor-eye,direction), N=sin^2+cos^2. Keep the endpoint multiplied by
; N: endpoint*N = eye*N + D*direction. Signed48 arithmetic retains EVERY
; input fractional bit, including the sine table's small length variation.
; Membership in one of the five bounded convex cells, plus every
; crossed portal test,
; certifies the whole finite segment, even when a generous hit band extends
; beyond a wall. Regions0/1/2 are the old wing;3/4 the east hall/card room.
.proc c_finite_walls
    lda #0
    jsr square_direction
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_15:
        lda c_product+4-$100,y
        sta c_norm+4-$100,y
    iny
    bne compact_bytes_15
    lda #2
    jsr square_direction
    clc
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_16:
        lda c_product+4-$100,y
        adc c_norm+4-$100,y
        sta c_norm+4-$100,y
    iny
    bne compact_bytes_16
    ldx #0
    ldy #0
    jsr make_endpoint
    ldx #6
    ldy #2
    jsr make_endpoint
    lda c_endpoint+5
    ora c_endpoint+11
    jmi invalid
    ldx #0
    lda #16
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #240
    jsr boundary_compare
    jcs invalid
    ldx #6
    lda #16
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #240
    jsr boundary_compare
    jcs invalid
    lda #128
    jsr boundary_compare
    bcs old_z_cells
    ldx #0
    lda #128
    jsr boundary_compare
    jcs branch
    jmp room
old_z_cells:
    lda #176
    jsr boundary_compare
    bcc hall
    bne second_room
    lda shot_door_open
    jeq invalid                ; A finite hit exactly on a closed panel blocks.
    jmp hall
second_room:
    lda #2
    sta c_endpoint_region
    ldx #0
    lda #48
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #144
    jsr boundary_compare
    jcs invalid
    jmp c_chamfer_legal
hall:
    lda #1
    sta c_endpoint_region
    ldx #0
    lda #HALL_LEFT
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #HALL_RIGHT
    jsr boundary_compare
    jcs invalid
    sec
    rts
room:
    lda #0
    sta c_endpoint_region
    ldx #0
    lda #128
    jsr boundary_compare
    jcs invalid
    jmp c_chamfer_legal
branch:
    lda #176
    jsr boundary_compare
    bcc side_hall
    bne card_room
    lda shot_side_door_open
    jeq invalid               ; Exact contact with the closed side panel blocks.
    jmp side_hall
card_room:
    lda #4
    sta c_endpoint_region
    ldx #6
    lda #48
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #112
    jsr boundary_compare
    jcs invalid
    sec
    rts
side_hall:
    lda #3
    sta c_endpoint_region
    ldx #6
    lda #64
    jsr boundary_compare
    jcc invalid
    jeq invalid
    lda #96
    jsr boundary_compare
    jcs invalid
    sec
    rts
invalid:
    clc
    rts

; A=0(sin) or2(cos); both coefficients are adjacent signed16 values.
square_direction:
    tax
    lda c_sin,x
    sta c_value
    sta c_coeff
    lda c_sin+1,x
    sta c_value+1
    sta c_coeff+1
    bpl positive
    lda #$ff
    bne extend
positive:
    lda #0
extend:
    sta c_value+2
    sta c_value+3
    jmp c_multiply

; X=endpoint offset0/6, Y=coordinate/direction offset0/2.
make_endpoint:
    stx c_axis
    sty c_source_axis
    ldx #3
copy_norm:
    lda c_norm,x
    sta c_value,x
    dex
    bpl copy_norm
    lda shot_x,y
    sta c_coeff
    lda shot_x+1,y
    sta c_coeff+1
    jsr c_unsigned_multiply
    ldx c_axis
    .repeat 6,I
        lda c_product+I
        sta c_endpoint+I,x
    .endrepeat
    ldx #3
copy_depth:
    lda combat_depth,x
    sta c_value,x
    dex
    bpl copy_depth
    ldy c_source_axis
    lda c_sin,y
    sta c_coeff
    lda c_sin+1,y
    sta c_coeff+1
    jsr c_multiply
    ldx c_axis
    clc
    .repeat 6,I
        lda c_endpoint+I,x
        adc c_product+I
        sta c_endpoint+I,x
    .endrepeat
    rts

; Compare endpoint[X] against integer boundary A, both scaled by N.
; X stays0/6. Standard unsigned comparison C/Z flags return to the caller.
boundary_compare:
    stx c_axis
    sta c_coeff+1
    lda #0
    sta c_coeff
    ldx #3
copy_boundary_norm:
    lda c_norm,x
    sta c_value,x
    dex
    bpl copy_boundary_norm
    jsr c_unsigned_multiply
    ldx c_axis
    .repeat 6,I
        lda c_endpoint+5-I,x
        cmp c_product+5-I
        bne compared
    .endrepeat
compared:
    rts
.endproc

.segment "BANKCODE"
; Use the shot camera's floor, never the current producer/player position.
; Target floors follow their fixed home cells. The upper body boundary is
; inclusive: an eye40 shot from upstairs can touch actor1's standing head.
.proc c_vertical_eligible
    lda #PLAYER_EYE_ABOVE_FLOOR
    ldx shot_z+1
    cpx #ROOM2_STEP_Z
    bcc height_ready
    lda #(PLAYER_EYE_ABOVE_FLOOR+ROOM2_FLOOR)
height_ready:
    sta combat_eye_height
    ldx c_probe_index
    cmp target_floors,x
    bcc invalid
    lda target_floors,x
    clc
    adc #TARGET_BODY_HEIGHT
    cmp combat_eye_height      ; Carry set for eye<=target top, including40.
    rts
invalid:
    clc
    rts
target_floors:
    .byte 0,ROOM2_FLOOR
.endproc

; Exact rational check for either room diagonal. Endpoint coordinates
; retain their common norm N, including every fractional/trig-table bit.
; Each room compares (x-cornerX)+z<cornerZ, equivalent to x+z<240
; in storage or x+z<368 upstairs. Its intermediate
; stays positive and comfortably fits48bits. The endpoint is scratch after
; this check: subsequent doorway tests use the original shot/direction.
.proc c_chamfer_legal
    ldx #0
    ldy c_endpoint_region
    lda diagonal_corner_x,y
    jsr c_finite_walls::boundary_compare
    bcc valid
    beq valid
    sec
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-6)
compact_bytes_17:
        lda c_endpoint+6-$100,y
        sbc c_product+6-$100,y        ; Remove the current room diagonal corner X.
        sta c_endpoint+6-$100,y
    iny
    bne compact_bytes_17
    clc
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-6)
compact_bytes_18:
        lda c_endpoint+6-$100,y
        adc c_endpoint+6+6-$100,y
        sta c_endpoint+6-$100,y
    iny
    bne compact_bytes_18
    ldy c_endpoint_region
    lda diagonal_corner_z,y
    jsr c_finite_walls::boundary_compare
    bcc valid
    clc                       ; Contact with the opaque wall blocks a shot.
    rts
valid:
    sec
    rts
diagonal_corner_x: .byte 112,0,128
diagonal_corner_z: .byte 128,0,240
.endproc
.segment "CODE"

; Positive32 * unsigned16 -> positive48, for norm*coordinate/boundary.
; Unsigned coefficients matter because legal Q8.8 coordinates exceed128.
.proc c_unsigned_multiply
    lda #0
    sta c_sign
    ldx #3
copy:
    lda c_value,x
    sta c_multiplicand,x
    dex
    bpl copy
    lda c_coeff
    sta c_multiplier
    lda c_coeff+1
    sta c_multiplier+1
    jmp c_multiply_unsigned_entry
.endproc

; Signed32 * signed16 -> signed48. Inputs c_value/c_coeff are preserved.
; Coordinate deltas can exceed signed16 Q8.8: the full signed32 input keeps
; all fractional bits. Lateral/depth and portal numerators still fit signed32.
; The 48-bit output also certifies the exact finite-wall ray endpoint below.
.proc c_multiply
    lda c_value+3
    eor c_coeff+1
    and #$80
    sta c_sign
    ldy #$fc
copy_multiplicand:
    lda c_value+4-$100,y
    sta c_multiplicand+4-$100,y
    iny
    bne copy_multiplicand
    lda c_value+3
    bpl value_positive
    sec
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-4)
compact_bytes_19:
        lda #0
        sbc c_multiplicand+4-$100,y
        sta c_multiplicand+4-$100,y
    iny
    bne compact_bytes_19
value_positive:
    lda c_coeff
    sta c_multiplier
    lda c_coeff+1
    sta c_multiplier+1
    bpl coefficient_positive
    sec
    lda #0
    sbc c_multiplier
    sta c_multiplier
    lda #0
    sbc c_multiplier+1
    sta c_multiplier+1
coefficient_positive:
::c_multiply_unsigned_entry:
    lda #0
    sta c_multiplicand+4
    sta c_multiplicand+5
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-6)
compact_bytes_20:
        sta c_product+6-$100,y
    iny
    bne compact_bytes_20
    ldx #16
next:
    lsr c_multiplier+1
    ror c_multiplier
    bcc no_add
    clc
    ; This inner multiply loop runs up to16 times per product: retain its
    ; unrolled carry chain, compacting only the less frequent setup/copies.
    .repeat 6,I
        lda c_product+I
        adc c_multiplicand+I
        sta c_product+I
    .endrepeat
no_add:
    asl c_multiplicand
    rol c_multiplicand+1
    rol c_multiplicand+2
    rol c_multiplicand+3
    rol c_multiplicand+4
    rol c_multiplicand+5
    dex
    bne next
    lda c_sign
    beq done
    sec
    ; Wrap Y through the byte span: INY/BNE preserve the arithmetic carry.
    ldy #($100-6)
compact_bytes_22:
        lda #0
        sbc c_product+6-$100,y
        sta c_product+6-$100,y
    iny
    bne compact_bytes_22
done:
    rts
.endproc

.include "../../src/railgun_trace.inc"
