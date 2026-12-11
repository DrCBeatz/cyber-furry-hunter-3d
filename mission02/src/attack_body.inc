; Producer-owned attack state, with elapsed time measured by displayed NMIs.
; The producer calls attack_update after player controls and shooting. Carry
; set permits actor_update; carry clear freezes the actor root and gait.
; Neither these routines nor their helpers touch the PPU or APU.
;
; Q8.8 root distance is exactly max(abs(dx),abs(dz)) + min(abs(dx),abs(dz))/2.
; A closed segment/box separating-axis test retains every fractional bit.
; The actor's doorway crossing is exact and strictly inside x64..96.
; The storage actor has melee range17 and retains immediate96-unit awareness.
; A thirty-refresh view adds127-unit awareness above low racks. The ranged
; guard retains immediate96-unit awareness. The
; first actor tests player Z<176 and the second Z>=128, bounding each test
; to its own room and adjoining corridor with one doorway intersection.
; Actors remain confined to their assigned room, including at the doorway.
; Guard chest/player eye segments have world heights32 on floor0 and40 on
; floor8. Across the shallow step, linear interpolation stays strictly inside
; the aperture y8..48; both directions can therefore use the same X/Z test.
; Within room2 both legal endpoints lie in its convex chamfered footprint,
; so the segment cannot leave through the new diagonal wall.
.setcpu "6502"
.macpack longbranch
.include "collision.inc"
.include "death.inc"
.assert PLAYER_EYE_ABOVE_FLOOR>STEP_APERTURE_BOTTOM,error,"Melee chest segment must clear the step"
.assert PLAYER_EYE_ABOVE_FLOOR+ROOM2_FLOOR<STEP_APERTURE_TOP,error,"Melee chest segment must clear the lintel"
.if ATTACK_RANGED
ATTACK_REACH=96
ATTACK_WINDUP_REFRESHES=30
.import projectile_active,projectile_launch,ranged_prepare,ranged_hold
.export attack_distance_twice=at_sum
.else
ATTACK_REACH=MELEE_REACH
ATTACK_NOTICE_REFRESHES=30
ATTACK_NOTICE_REACH=127
.importzp scene_figure_line_count
.export attack_notice_refreshes=ATTACK_NOTICE_REFRESHES
.export attack_notice_reach=ATTACK_NOTICE_REACH
.export attack_notice_player
.assert ATTACK_NOTICE_REACH<128,error,"Awareness distance must fit doubled Q8.8"
.assert PLAYER_EYE_ABOVE_FLOOR>24,error,"Awareness chest ray must clear the low rack"
; Minimum visible warning before preparing the strike picture: 36 refreshes.
ATTACK_WINDUP_REFRESHES=36
.endif
MELEE_IMPACT_MIN_REFRESHES=1
.if !::ATTACK_RANGED
.export melee_impact_min_refreshes=MELEE_IMPACT_MIN_REFRESHES
.endif
ATTACK_STRIKE_REFRESHES=12
ATTACK_RECOVERY_REFRESHES=45
.export attack_windup_refreshes=ATTACK_WINDUP_REFRESHES
.export attack_strike_refreshes=ATTACK_STRIKE_REFRESHES
.export attack_recovery_refreshes=ATTACK_RECOVERY_REFRESHES
.import actor_x,actor_z,actor_pose
.importzp player_x,player_z,figure_visible,nv_flip,display_valid
.export attack_reset,attack_update,attack_nmi,attack_in_range
.export attack_detect_player,attack_awake
.export attack_state,attack_age,attack_token
.export attack_seen_token,attack_seen_state,attack_outcome
.export attack_attempts
.if ATTACK_SECOND
.import player_hp,attack_sound,player_hits
.import door_open,display_door_open
.else
.export player_hp,attack_sound,player_hits
.endif
.assert actor_z=actor_x+2,lderror,"Actor coordinates must be adjacent"
.assert player_z=player_x+2,lderror,"Player coordinates must be adjacent"

ATTACK_CHASE=0
ATTACK_WINDUP=1
ATTACK_STRIKE=2
ATTACK_RECOVER=3
ATTACK_DEAD=4

.segment "BSS"
.if !::ATTACK_SECOND
player_hp: .res 1
attack_sound: .res 1
player_hits: .res 1
.endif
attack_state: .res 1
attack_age: .res 1
attack_token: .res 1
attack_seen_token: .res 1
attack_seen_state: .res 1
attack_outcome: .res 1      ; Sleeping melee guard reuses this as notice-pending.
attack_attempts: .res 2
attack_awake: .res 1         ; Sticky once noticed or hit, reset per mission.
; Geometry scratch belongs only to the producer; NMI uses no scratch.
at_axis_limit: .res 1
at_range_limit: .res 1
at_delta: .res 4
at_abs: .res 4
at_sum: .res 2
at_corner_x: .res 1
at_corner_z: .res 1
at_orientation: .res 4
at_value: .res 2
at_coefficient: .res 2
at_multiplicand: .res 4
at_multiplier: .res 2
at_product: .res 4
at_sign: .res 1

.segment "CODE"
.proc attack_reset
    lda #0
    sta attack_state
    sta attack_age
    sta attack_token
    sta attack_outcome
    sta attack_attempts
    sta attack_attempts+1
    sta attack_awake
    sta actor_pose          ; A sleeping guard stands in its neutral pose.
 .if !::ATTACK_SECOND
    sta attack_sound
    sta player_hits
    lda #3
    sta player_hp
 .endif
 .if ::ATTACK_RANGED
    lda #0
    sta ranged_hold
 .endif
    lda #$ff
    sta attack_seen_token
    sta attack_seen_state
    rts
.endproc

; Called after all PPU work. A flip publishes the producer's state/token.
; A new token starts at age zero on its first visible NMI. Subsequent visible
; refreshes advance once, saturating at 255, including unchanged-frame NMIs.
; Checking both fields prevents aging a partially written state transition.
.proc attack_nmi
    ; An invalid display cannot acknowledge a warning or advance its age,
    ; including a stale flip flag during encounter reset.
    lda display_valid
    beq done
    lda nv_flip
    beq age
    lda attack_state
    sta attack_seen_state
    lda attack_token
    cmp attack_seen_token
    sta attack_seen_token
    beq age
    lda #0
    sta attack_age
    rts
age:
    lda attack_state
    cmp attack_seen_state
    bne done
    lda attack_token
    cmp attack_seen_token
    bne done
    lda attack_age
    cmp #$ff
    beq done
    inc attack_age
done:
    rts
.endproc

; Both attack decisions share the always-resident runtime bank with steering.
; NMI acknowledgement remains in fixed code.
.segment "BANKCODE"
.proc attack_update
    lda player_hp
    jeq player_dead
    lda figure_visible
    bne enemy_alive
    ; A defeated actor becomes a stationary, non-solid floor pose. Reuse the
    ; per-actor publication token so its lifetime begins with its first picture.
 .if ::ATTACK_RANGED
    lda #0
    sta ranged_hold
 .endif
    lda attack_state
    cmp #ATTACK_DEAD
    beq corpse_age
    lda #ENEMY_DEATH_POSE
    sta actor_pose
    lda #ATTACK_DEAD
    jmp transition
corpse_age:
    lda display_valid
    beq corpse_wait
    lda attack_seen_state
    cmp #ATTACK_DEAD
    bne corpse_wait
    lda attack_token
    cmp attack_seen_token
    bne corpse_wait
    lda attack_age
    cmp #ENEMY_DEATH_REFRESHES
    bcc corpse_wait
    ; Pose zero marks an expired corpse. The persistent DEAD state prevents
    ; another death transition on subsequent updates. Return C clear to keep
    ; its root frozen and exclude it from movement, including the expiry frame.
    lda #0
    sta actor_pose
    ; Share the frozen return with an unexpired corpse.
corpse_wait:
    clc
    rts
chase:
    sec
    rts
enemy_alive:
    lda attack_awake
    bne awake
 .if !::ATTACK_RANGED
    jsr attack_notice_player
 .else
    jsr attack_detect_player
 .endif
    jcc sleeping
    lda #1
    sta attack_awake
awake:
    lda attack_state
    beq consider_attack
    cmp #ATTACK_DEAD
    bcs freeze
    ; No timed transition is possible until this exact picture is published.
    lda display_valid
    beq freeze
    lda attack_state
    cmp attack_seen_state
    bne freeze
    lda attack_token
    cmp attack_seen_token
    bne freeze
    lda attack_state
    cmp #ATTACK_WINDUP
    beq windup
    cmp #ATTACK_STRIKE
    beq strike
    lda attack_age
    cmp #ATTACK_RECOVERY_REFRESHES
    bcc freeze
    lda #ATTACK_CHASE
    sta attack_state
    inc attack_token
 .if !::ATTACK_RANGED
    jmp chase
 .else
    jmp consider_attack
 .endif
consider_attack:
 .if ::ATTACK_RANGED
    ; Reconsider range and sightline even while a prior shot is airborne.
    ; Hold through the wider restart threshold to avoid boundary shuffling.
    jsr ranged_prepare
    bcc chase
    lda projectile_active
    bne freeze
 .else
    jsr attack_in_range
    bcc chase
 .endif
    lda #0
    sta attack_outcome
    lda #3
    sta actor_pose
    lda #ATTACK_WINDUP
    bne transition         ; Same state/token publication tail as other poses.
freeze:
    clc
    rts
sleeping:
    lda #0
    sta actor_pose
    clc
    rts
windup:
    lda attack_age
    cmp #ATTACK_WINDUP_REFRESHES
    bcc freeze
    inc attack_attempts
    bne :+
    inc attack_attempts+1
:
 .if ::ATTACK_RANGED
    jsr attack_in_range
    lda #1
    bcc impact_outcome
    ; The projectile starts after this update's movement. Publication of this
    ; picture precedes its first movement step and any possible impact.
    jsr projectile_launch
    lda #1
    bcc impact_outcome
    lda #3                  ; Distinguish an actual launch from a cancelled shot.
impact_outcome:
    sta attack_outcome
    lda player_hp
    beq player_dead
    lda #4
    sta actor_pose
    lda #ATTACK_STRIKE
    bne transition
strike:
 .else
    ; Publish the lowered weapon first. Damage must never precede the strike
    ; picture, including a fatal hit that immediately starts the shutdown.
    lda #4
    sta actor_pose
    lda #ATTACK_STRIKE
    bne transition
strike:
    ; The shared state/token gate above guarantees this exact pose is visible.
    ; Wait at most one active refresh here instead of building a duplicate
    ; strike picture. Pause parks the producer inside NMI and resumes this wait.
impact_wait:
    lda attack_age
    cmp #MELEE_IMPACT_MIN_REFRESHES
    bcc impact_wait
    lda attack_outcome
    bne strike_age
    ; Resolve once using the current player position, retaining the last
    ; opportunity to dodge. Zero remains reserved for an unresolved strike.
    jsr attack_in_range
    lda #1
    bcc impact_outcome
    inc player_hits
    dec player_hp
    lda #3                  ; Shared enhanced player-damage impact.
    sta attack_sound
    lda #2                  ; Preserve the shared successful-hit outcome.
impact_outcome:
    sta attack_outcome
    lda player_hp
    beq player_dead
strike_age:
 .endif
    lda attack_age
    cmp #ATTACK_STRIKE_REFRESHES
    bcc freeze
    lda #0
    sta actor_pose
    lda #ATTACK_RECOVER
transition:
    sta attack_state
    inc attack_token
    clc
    rts
player_dead:
 .if ::ATTACK_RANGED
    lda #0
    sta ranged_hold
 .endif
    lda attack_state
    cmp #ATTACK_DEAD
    beq freeze
    lda #0
    sta actor_pose
    lda #ATTACK_DEAD
    bne transition
.endproc
.if !::ATTACK_RANGED
.export melee_impact_wait=attack_update::impact_wait

; Preserve the original immediate96-unit, rack-blocked proximity sensor.
; Beyond that sensor, a preceding picture containing this guard can start
; the longer eye/chest sightline notice. Its dormant publication age supplies
; the refresh clock without reserving RAM; pause already freezes attack_nmi.
.proc attack_notice_player
    lda #97
    jsr attack_test_target
    bcs noticed
    lda display_valid
    beq forget
    lda scene_figure_line_count
    beq forget
    jsr attack_detect_player
    bcc forget
    lda attack_outcome
    bne elapsed
    inc attack_outcome
    lda #0
    sta attack_age
    clc
    rts
elapsed:
    lda attack_age
    cmp #ATTACK_NOTICE_REFRESHES
    bcc done
noticed:
    lda #0
    sta attack_outcome
done:
    rts
forget:
    lda #0
    sta attack_outcome
    sta attack_age
    clc
    rts
.endproc
.endif

.segment "CODE"
; Carry set means the current player root is eligible at the selected range.
; Distance uses 2*max+min <= 2*reach, retaining the fractional boundary. The
; attack and awareness entries share geometry with separate range limits.
attack_in_range:
    lda #(ATTACK_REACH+1)
    bne attack_test_target
attack_detect_player:
 .if !::ATTACK_RANGED
    lda #(ATTACK_NOTICE_REACH+1)
 .else
    lda #97                 ; Ranged awareness reaches96 units immediately.
 .endif
.proc attack_test_target
    sta at_axis_limit
    sec
    sbc #1
    asl
    sta at_range_limit
 .if !::ATTACK_SECOND
    ; Bound the storage sightline to the first room and adjoining corridor.
    ; The first door's exact aperture test below therefore remains sufficient.
    lda player_z+1
    cmp #176
    jcs invalid
 .else
    ; The second guard can see its room and the adjoining hall. This bound
    ; keeps the existing exact aperture test sufficient for either range.
    lda player_z+1
    cmp #128
    jcc invalid
 .endif
    ldx #2
delta_axis:
    sec
    lda player_x,x
    sbc actor_x,x
    sta at_delta,x
    sta at_abs,x
    lda player_x+1,x
    sbc actor_x+1,x
    sta at_delta+1,x
    sta at_abs+1,x
    bcs positive
    sec
    lda #0
    sbc at_abs,x
    sta at_abs,x
    lda #0
    sbc at_abs+1,x
    sta at_abs+1,x
positive:
    ; Early rejection also bounds the signed products used by the LOS test.
    lda at_abs+1,x
    cmp at_axis_limit
    jcs invalid
    dex
    dex
    bpl delta_axis
    ldx #0
    ldy #2
    lda at_abs+1
    cmp at_abs+3
    bcc z_major
    bne distance
    lda at_abs
    cmp at_abs+2
    bcs distance
z_major:
    ldx #2
    ldy #0
distance:
    lda at_abs,x
    asl
    sta at_sum
    lda at_abs+1,x
    rol
    sta at_sum+1
    clc
    lda at_sum
    adc at_abs,y
    sta at_sum
    lda at_sum+1
    adc at_abs+1,y
    jcs invalid              ; Wide launch ranges can overflow 16-bit Q8.8.
    sta at_sum+1             ; Expose the complete doubled range to steering.
    cmp at_range_limit
    bcc box
    jne invalid
    lda at_sum
    jne invalid
box:
 .if !::ATTACK_SECOND
    ; Only the extended view sensor joins eye/chest height32 over top24.
    ; Original proximity awareness and melee strikes retain the solid rack.
    lda at_axis_limit
    cmp #(ATTACK_NOTICE_REACH+1)
    beq doorway
    ; Rectangle normals: both endpoints strictly outside one slab means no
    ; intersection. Boundary contact stays in the candidate set and blocks.
    ldx #2
slab:
    lda actor_x+1,x
    cmp box_min,x
    bcs high_slab
    lda player_x+1,x
    cmp box_min,x
    jcc doorway
high_slab:
    lda actor_x+1,x
    cmp box_max,x
    bcc next_slab
    bne actor_above
    lda actor_x,x
    beq next_slab
actor_above:
    lda player_x+1,x
    cmp box_max,x
    bcc next_slab
    jne doorway
    lda player_x,x
    jne doorway
next_slab:
    dex
    dex
    bpl slab

    ; The segment normal is the remaining separating axis. Select corners
    ; maximizing/minimizing dx*(cornerZ-rootZ)-dz*(cornerX-rootX).
    lda #72
    ldx at_delta+3
    bpl :+
    lda #104
:
    sta at_corner_x
    lda #96
    ldx at_delta+1
    bpl :+
    lda #64
:
    sta at_corner_z
    jsr orientation
    lda at_orientation+3
    bmi doorway
    ; Opposite corners give the exact minimum and maximum of a linear form.
    lda #176
    sec
    sbc at_corner_x
    sta at_corner_x
    lda #160
    sec
    sbc at_corner_z
    sta at_corner_z
    jsr orientation
    lda at_orientation+3
    bmi invalid
    ora at_orientation+2
    ora at_orientation+1
    ora at_orientation
    beq invalid
 .endif
doorway:
 .if ::ATTACK_SECOND
    ; Second actor is above z176. Only a player on/below that plane crosses
    ; its doorway; dz is negative, reversing the orientation inequalities.
    lda player_z+1
    cmp #176
    bcc crossing
    bne valid
    lda player_z
    bne valid
crossing:
    ; A strike may not pass a live closed panel or an opening that has not
    ; yet appeared in the displayed picture used for its warning/impact.
    lda door_open
    beq invalid
    lda display_door_open
    beq invalid
    lda #176
 .else
    ; Actor roots remain below z128. Only a player on or beyond the doorway
    ; plane requires a portal test; dz is then positive and nonzero.
    lda player_z+1
    cmp #128
    bcc valid
    lda #128
 .endif
    sta at_corner_z
    lda #64
    sta at_corner_x
    jsr orientation
    lda at_orientation+3
 .if ::ATTACK_SECOND
    bpl invalid
 .else
    bmi invalid
    ora at_orientation+2
    ora at_orientation+1
    ora at_orientation
    beq invalid
 .endif
    lda #96
    sta at_corner_x
    jsr orientation
    lda at_orientation+3
 .if ::ATTACK_SECOND
    bmi invalid
    ora at_orientation+2
    ora at_orientation+1
    ora at_orientation
    beq invalid
 .else
    bpl invalid
 .endif
valid:
    sec
    rts
invalid:
    clc
    rts
box_min:
 .if !::ATTACK_SECOND
    .byte 72,0,64
box_max:
    .byte 104,0,96
 .endif
.endproc

; Signed exact Q16 orientation of a corner against the root-to-player line.
; The preceding range/slab checks keep all signed 16-bit factors in range.
.proc orientation
    sec
    lda #0
    sbc actor_z
    sta at_value
    lda at_corner_z
    sbc actor_z+1
    sta at_value+1
    lda at_delta
    sta at_coefficient
    lda at_delta+1
    sta at_coefficient+1
    jsr multiply
    ldx #3
copy:
    lda at_product,x
    sta at_orientation,x
    dex
    bpl copy
    sec
    lda #0
    sbc actor_x
    sta at_value
    lda at_corner_x
    sbc actor_x+1
    sta at_value+1
    lda at_delta+2
    sta at_coefficient
    lda at_delta+3
    sta at_coefficient+1
    jsr multiply
    sec
    .repeat 4,I
        lda at_orientation+I
        sbc at_product+I
        sta at_orientation+I
    .endrepeat
    rts
.endproc

; Signed 16 by signed 16 -> signed 32. Preserve both input factors.
.proc multiply
    lda at_value+1
    eor at_coefficient+1
    and #$80
    sta at_sign
    lda at_value
    sta at_multiplicand
    lda at_value+1
    sta at_multiplicand+1
    bpl value_positive
    sec
    lda #0
    sbc at_multiplicand
    sta at_multiplicand
    lda #0
    sbc at_multiplicand+1
    sta at_multiplicand+1
value_positive:
    lda at_coefficient
    sta at_multiplier
    lda at_coefficient+1
    sta at_multiplier+1
    bpl coefficient_positive
    sec
    lda #0
    sbc at_multiplier
    sta at_multiplier
    lda #0
    sbc at_multiplier+1
    sta at_multiplier+1
coefficient_positive:
    lda #0
    sta at_multiplicand+2
    sta at_multiplicand+3
    sta at_product
    sta at_product+1
    sta at_product+2
    sta at_product+3
    ldx #16
next_bit:
    lsr at_multiplier+1
    ror at_multiplier
    bcc no_add
    clc
    .repeat 4,I
        lda at_product+I
        adc at_multiplicand+I
        sta at_product+I
    .endrepeat
no_add:
    asl at_multiplicand
    rol at_multiplicand+1
    rol at_multiplicand+2
    rol at_multiplicand+3
    dex
    bne next_bit
    lda at_sign
    beq done
    sec
    .repeat 4,I
        lda #0
        sbc at_product+I
        sta at_product+I
    .endrepeat
done:
    rts
.endproc
