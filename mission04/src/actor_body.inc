; Original walking actor. All state is producer-owned BSS; never call this
; from NMI or while a frame's geometry/upload is in progress. The producer
; snapshots the result for rendering and only promotes that snapshot on flip.
; Shots use the displayed snapshot, not these live coordinates.
;
; A=elapsed NTSC refreshes, capped at8. Four gait phases select poses1,0,2,0,
; advancing every2 world units of accepted dominant-axis travel, with no root
; bob. The max norm deliberately counts a diagonal step like a cardinal step,
; rather than measuring Euclidean distance. Mode0 adds1/4 unit per refresh
; for an in-place comparison; mode1 pursues the player
; at <=1/4 world unit per axis per refresh (diagonal <=0.354). The inexpensive
; max(abs(dx),abs(dz))+min/2 distance stops pursuit at12 world units. Blocked
; pursuit rests in neutral pose0 and resets the stride/phase. Dead actors
; freeze coordinates and phase. The Q8.8 stride remainder is always below2;
; <=1/4 unit per tick and <=8 ticks allow at most one phase boundary per call.
;
; Per-instance radius7 room bounds keep each encounter in its own room.
; Both exclude the player's strict radius11 square and the other actor's
; margin. Exact contact is legal. Each bounded axis step is certified
; separately, allowing sliding without tunnelling. Neither Mission04 room
; has a rack; the obsolete rack proxy/collider is explicitly disabled.
.setcpu "6502"
.macpack longbranch
.include "collision.inc"
.importzp player_x,player_z,figure_visible
.export actor_reset,actor_update,actor_x,actor_z,actor_pose,actor_mode
.export actor_phase,actor_stride,actor_tick_count,actor_moved
.ifndef WALKER_PURSUIT
WALKER_PURSUIT=1
.endif
.ifndef ACTOR_STEP_Q8
ACTOR_STEP_Q8=64
.endif
.assert ACTOR_STEP_Q8>0 .and ACTOR_STEP_Q8<=64,error,"Actor step must fit collision and gait bounds"
.assert WALKER_PURSUIT=0 .or WALKER_PURSUIT=1,error,"WALKER_PURSUIT must be 0 or 1"
.assert player_z=player_x+2,lderror,"Actor's indexed player coordinates must be adjacent"

.segment "BSS"
actor_x: .res 2
actor_z: .res 2
actor_pose: .res 1
actor_mode: .res 1
actor_phase: .res 1
actor_stride: .res 2
actor_tick_count: .res 2
actor_moved: .res 1
a_ticks: .res 1
a_delta: .res 4
a_step: .res 4
a_candidate: .res 4
a_negative: .res 1
a_temp: .res 2
a_progress: .res 1
.if ACTOR_HAS_RACK
.include "rack_navigation.inc"
.endif

.segment "BANKCODE"
.proc actor_reset
    lda #0
    sta actor_x
    sta actor_z
    sta actor_phase
    sta actor_stride
    sta actor_stride+1
    sta actor_tick_count
    sta actor_tick_count+1
    sta actor_moved
    lda #ACTOR_SPAWN_X
    sta actor_x+1
    lda #ACTOR_SPAWN_Z
    sta actor_z+1
    lda #1
    sta actor_pose
    lda #WALKER_PURSUIT
    sta actor_mode
    rts
.endproc

.proc actor_update
    cmp #9
    bcc :+
    lda #8
:
    sta a_ticks
    cmp #0
    jeq done
    lda figure_visible
    jeq done
    ; Pursuit is active only in this actor's room or the connecting hall.
    ; Do not spend movement/collision work on the other unseen encounter.
 .if ::ACTOR_ROOM=4
    ; The card guard stays in its room and only pursues a nearby player in
    ; that room or the adjoining sidehall. Sticky alert state is retained
    ; while the player retreats around the entry-room bend.
    lda player_x+1
    cmp #128
    jcc done
    lda player_z+1
    cmp #48
    jcc done
    cmp #112
    bcc card_player_ready
    jne done
    lda player_z
    jne done
card_player_ready:
 .elseif ::ACTOR_ROOM=0
    lda player_z+1
    cmp #176
    jcs done
 .else
    lda player_z+1
    cmp #128
    jcc done
 .endif
next_tick:
    lda #0
    sta actor_moved
    lda #ACTOR_STEP_Q8
    sta a_progress
    lda actor_mode
    jeq animate
    lda #0
    sta a_progress
 .if ::ACTOR_HAS_RACK
    jsr rack_navigation_prepare
 .endif
    ; Unsigned subtraction carry determines direction. Testing the sign bit
    ; would be wrong for legal opposite-corner distances greater than128.
    ldx #2
delta_axis:
    sec
 .if ::ACTOR_HAS_RACK
    lda rack_goal,x
 .else
    lda player_x,x
 .endif
    sbc actor_x,x
    sta a_delta,x
 .if ::ACTOR_HAS_RACK
    lda rack_goal+1,x
 .else
    lda player_x+1,x
 .endif
    sbc actor_x+1,x
    sta a_delta+1,x
    lda #0
    sta a_negative
    bcs magnitude
    inc a_negative
    sec
    lda #0
    sbc a_delta,x
    sta a_delta,x
    lda #0
    sbc a_delta+1,x
    sta a_delta+1,x
magnitude:
    lda a_delta+1,x
    bne full_step
    lda a_delta,x
    cmp #ACTOR_STEP_Q8
    bcc have_step
full_step:
    lda #ACTOR_STEP_Q8
have_step:
    sta a_step,x
    lda #0
    sta a_step+1,x
    lda a_negative
    beq next_delta
    sec
    lda #0
    sbc a_step,x
    sta a_step,x
    lda #0
    sbc a_step+1,x
    sta a_step+1,x
next_delta:
    dex
    dex
    bpl delta_axis

 .if ::ACTOR_HAS_RACK
    ; Corner/proxy goals must be reached, so the player-distance stop only
    ; applies when the navigation target is the actual player position.
    lda rack_detour
    bne move
 .endif
    ; Exact Q8.8 max+half-min threshold (half rounds down one fractional bit).
    ldx #0
    ldy #2
    lda a_delta+1
    cmp a_delta+3
    bcc z_major
    bne distance
    lda a_delta
    cmp a_delta+2
    bcs distance
z_major:
    ldx #2
    ldy #0
distance:
    lda a_delta+1,y
    lsr
    sta a_temp+1
    lda a_delta,y
    ror
    clc
    adc a_delta,x
    sta a_temp
    lda a_temp+1
    adc a_delta+1,x
    cmp #12
    jcc idle
    bne move
    lda a_temp
    jeq idle
move:
    ldx #3
copy_candidate:
    lda actor_x,x
    sta a_candidate,x
    dex
    bpl copy_candidate
    ldx #0
move_axis:
    clc
    lda actor_x,x
    adc a_step,x
    sta a_candidate,x
    lda actor_x+1,x
    adc a_step+1,x
    sta a_candidate+1,x
    jsr position_legal
    bcc rejected
    lda a_candidate,x
    sta actor_x,x
    lda a_candidate+1,x
    sta actor_x+1,x
    lda a_step,x
    ora a_step+1,x
    beq next_axis
    lda #1
    sta actor_moved
    ; Only certified, nonzero movement contributes. Signed steps are bounded
    ; to +/-64 fractional units, so the low byte suffices for the magnitude.
    lda a_step,x
    bpl step_magnitude
    eor #$ff
    clc
    adc #1
step_magnitude:
    cmp a_progress
    bcc next_axis
    sta a_progress
    jmp next_axis
rejected:
    lda actor_x,x
    sta a_candidate,x
    lda actor_x+1,x
    sta a_candidate+1,x
next_axis:
    inx
    inx
    cpx #4
    bcc move_axis
    lda actor_moved
    beq idle
animate:
    clc
    lda actor_stride
    adc a_progress
    sta actor_stride
    lda actor_stride+1
    adc #0
    sta actor_stride+1
    cmp #2
    bcc phase_ready
    sbc #2
    sta actor_stride+1
    inc actor_phase
    lda actor_phase
    and #3
    sta actor_phase
phase_ready:
    ldx actor_phase
    lda phase_pose,x
    sta actor_pose
    jmp tick_done
idle:
    lda #0
    sta actor_pose
    sta actor_phase
    sta actor_stride
    sta actor_stride+1
tick_done:
    inc actor_tick_count
    bne :+
    inc actor_tick_count+1
:
    dec a_ticks
    jne next_tick
done:
    rts
phase_pose:
    .byte 1,0,2,0
.endproc

; Carry set means legal. Preserve caller's axis X; A/Y are scratch.
.proc position_legal
    txa
    pha
    lda a_candidate+1
    cmp #ACTOR_MIN_X
    jcc invalid
    cmp #ACTOR_MAX_X
    bcc z_min
    jne invalid
    lda a_candidate
    jne invalid
z_min:
    lda a_candidate+3
    cmp #ACTOR_MIN_Z
    jcc invalid
    cmp #ACTOR_MAX_Z
    bcc box
    jne invalid
    lda a_candidate+2
    jne invalid
box:
 .if ::ACTOR_ROOM<>4
    ; Exact Q8.8 sum. The first-room inset is below256, so carry rejects;
    ; the upper-room inset is above256, so carry selects its remaining byte.
    ; The radius-seven axis-aligned body stays inside both room chamfers.
    clc
    lda a_candidate
    adc a_candidate+2
    sta a_temp
    lda a_candidate+1
    adc a_candidate+3
 .if ::ACTOR_ROOM=0
    jcs invalid
    cmp #ACTOR_ROOM1_CHAMFER_SUM
 .else
    bcc box_test
    cmp #(ACTOR_CHAMFER_SUM-256)
 .endif
    bcc box_test
    jne invalid
    lda a_temp
    jne invalid
 .endif
box_test:
 .if ::ACTOR_HAS_RACK
    lda a_candidate+1
    cmp #(40-ACTOR_BODY_RADIUS)
    bcc player
    bne box_x_high
    lda a_candidate
    beq player
box_x_high:
    lda a_candidate+1
    cmp #(72+ACTOR_BODY_RADIUS)
    bcs player
    lda a_candidate+3
    cmp #(64-ACTOR_BODY_RADIUS)
    bcc player
    bne box_z_high
    lda a_candidate+2
    beq player
box_z_high:
    lda a_candidate+3
    cmp #(96+ACTOR_BODY_RADIUS)
    bcc invalid
 .endif
player:
    ldx #2
player_axis:
    sec
    lda a_candidate,x
    sbc player_x,x
    sta a_temp
    lda a_candidate+1,x
    sbc player_x+1,x
    bcs player_absolute
    sta a_temp+1
    sec
    lda #0
    sbc a_temp
    lda #0
    sbc a_temp+1
player_absolute:
    cmp #PLAYER_ACTOR_DISTANCE
    bcs other_actor
    dex
    dex
    bpl player_axis
    jmp invalid
other_actor:
    ; Living actors keep a separate peer-spacing margin. Test after each
    ; axis step, preserving sliding and releasing a killed partner.
    lda actor_other_visible
    beq valid
    ldx #2
other_axis:
    sec
    lda a_candidate,x
    sbc actor_other_x,x
    sta a_temp
    lda a_candidate+1,x
    sbc actor_other_x+1,x
    bcs other_absolute
    sta a_temp+1
    sec
    lda #0
    sbc a_temp
    lda #0
    sbc a_temp+1
other_absolute:
    cmp #ACTOR_PAIR_DISTANCE
    bcs valid
    dex
    dex
    bpl other_axis
invalid:
    clc
    pla
    tax
    rts
valid:
    sec
    pla
    tax
    rts
.endproc
