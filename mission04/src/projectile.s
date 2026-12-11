; One producer-owned, non-homing projectile shared by the two ranged guards.
; Q8.8 coordinates and signed Q8.8 velocity. Each refresh advances at most
; half a world unit on either axis. The radius-one collision margin
; therefore exceeds a complete substep, including at a wall or door seam.
; World height28 matches relay muzzle28 and core muzzle20 above floor8.
; Launch follows update in the producer, publishing the launch position
; before the projectile can advance on a subsequent picture.
.setcpu "6502"
.macpack longbranch
.include "armored.inc"
.import actor_x,actor_z,actor2_x,actor2_z,door_open,side_door_open
.import player_hp,player_hits,attack_sound
.importzp player_x,player_z,display_valid,nv_flip
.export projectile_reset,projectile_launch,projectile_launch_standard,projectile_update
.export projectile_active,projectile_x,projectile_z,projectile_dx,projectile_dz
.export projectile_age,projectile_outcome
.export projectile_nmi,projectile_seen_state,projectile_impact_age
.export projectile_speed_q8=ARMORED_PROJECTILE_SPEED_Q8
.export projectile_damage=ARMORED_PROJECTILE_DAMAGE
.export standard_projectile_speed_q8=128,standard_projectile_damage=1
.export projectile_owner,projectile_hit_damage
.assert ARMORED_PROJECTILE_DAMAGE=2,error,"Owner plus one damage encoding requires armored damage2"

PROJECTILE_RADIUS=1
PROJECTILE_PLAYER_REACH=5
PROJECTILE_HEIGHT=28
PROJECTILE_IMPACT_REFRESHES=18
.assert PROJECTILE_RADIUS*256>128,error,"Collision margin must exceed either projectile substep"
.assert PROJECTILE_HEIGHT>8 .and PROJECTILE_HEIGHT<48,error,"Projectile must clear the step and lintel"

.segment "BSS"
projectile_active: .res 1 ; 0 idle, 1 moving bolt, 2 stationary world impact
projectile_seen_state: .res 1
projectile_impact_age: .res 1
projectile_x: .res 2
projectile_z: .res 2
projectile_dx: .res 2
projectile_dz: .res 2
projectile_age: .res 1
projectile_outcome: .res 1 ; 0 flying/idle,1 player,2 world,3 lifetime
projectile_owner: .res 1   ; Latched at launch,0 relay or1 armored core.
projectile_hit_damage: .res 1
p_absolute: .res 4
p_negative: .res 3 ; signs at the matching X/Z offsets0 and2
p_denominator: .res 2
p_remainder: .res 2
p_quotient: .res 1
p_bits: .res 1
p_axis: .res 1
p_ticks: .res 1
p_candidate: .res 4
p_sum: .res 2
.assert projectile_z=projectile_x+2,lderror,"Projectile coordinates must be adjacent"
.assert projectile_dz=projectile_dx+2,lderror,"Projectile velocities must be adjacent"
.assert actor2_z=actor2_x+2,lderror,"Actor coordinates must be adjacent"
.assert actor_z=actor_x+2,lderror,"Relay actor coordinates must be adjacent"
.assert player_z=player_x+2,lderror,"Player coordinates must be adjacent"

.segment "BANKCODE"
.proc projectile_reset
    lda #0
    sta projectile_active
    sta projectile_seen_state
    sta projectile_impact_age
    sta projectile_age
    sta projectile_outcome
    sta projectile_owner
    sta projectile_hit_damage
    ldx #7
clear:
    sta projectile_x,x
    dex
    bpl clear
    rts
.endproc

; Entry selection is complete before checking the shared slot. A busy slot
; retains its owner, damage, position and velocity even if the other guard fires.
projectile_launch:
    ldx #1
    bne projectile_launch_owner
projectile_launch_standard:
    ldx #0
.proc projectile_launch_owner
    lda projectile_active
    jne failed
    stx projectile_owner
    txa
    clc
    adc #1
    sta projectile_hit_damage
    ldx #3
    lda projectile_owner
    beq copy_relay
copy_core:
    lda actor2_x,x
    sta projectile_x,x
    dex
    bpl copy_core
    bmi origin_ready
copy_relay:
    lda actor_x,x
    sta projectile_x,x
    dex
    bpl copy_relay
origin_ready:
    ldx #2
delta:
    lda #0
    sta p_negative,x
    sec
    lda player_x,x
    sbc projectile_x,x
    sta p_absolute,x
    lda player_x+1,x
    sbc projectile_x+1,x
    sta p_absolute+1,x
    bcs positive
    inc p_negative,x
    sec
    lda #0
    sbc p_absolute,x
    sta p_absolute,x
    lda #0
    sbc p_absolute+1,x
    sta p_absolute+1,x
positive:
    dex
    dex
    bpl delta
    ldx #0
    ldy #2
    lda p_absolute+1
    cmp p_absolute+3
    bcc z_major
    bne denominator
    lda p_absolute
    cmp p_absolute+2
    bcs denominator
z_major:
    ldx #2
    ldy #0
denominator:
    ; max(abs(dx),abs(dz)) + min(abs(dx),abs(dz))/2, retaining Q8.8.
    lda p_absolute+1,y
    lsr
    sta p_denominator+1
    lda p_absolute,y
    ror
    sta p_denominator
    clc
    lda p_denominator
    adc p_absolute,x
    sta p_denominator
    lda p_denominator+1
    adc p_absolute+1,x
    sta p_denominator+1
    bcs failed
    ora p_denominator
    beq failed
    ldx #2
axis:
    stx p_axis
    jsr velocity
    ; The ordinary shot uses the normalized half-unit velocity directly.
    ldx projectile_owner
    beq scaled
    ; Scale the armored shot by three quarters.
    ; This runs once per launch. Both axes use the same scale, retaining the
    ; aimed direction within one Q0.8 unit, with no extra flight-time work.
    sta p_quotient
    lsr
    lsr
    sta p_remainder
    lda p_quotient
    sec
    sbc p_remainder
scaled:
    ldx p_axis
    sta projectile_dx,x
    lda #0
    sta projectile_dx+1,x
    lda p_negative,x
    beq next
    sec
    lda #0
    sbc projectile_dx,x
    sta projectile_dx,x
    lda #0
    sbc projectile_dx+1,x
    sta projectile_dx+1,x
next:
    dex
    dex
    bpl axis
    lda #0
    sta projectile_age
    sta projectile_outcome
    lda #1
    sta projectile_active
    sec
    rts
failed:
    clc
    rts
.endproc

; A=floor(128*abs(delta)/denominator), with a special exact-unit result.
; Eight restoring steps form the fractional quotient. A carry out of the
; remainder is the seventeenth bit and requires the same subtraction.
.proc velocity
    lda p_absolute,x
    sta p_remainder
    lda p_absolute+1,x
    sta p_remainder+1
    cmp p_denominator+1
    bcc fractional
    bne unit
    lda p_remainder
    cmp p_denominator
    bcc fractional
unit:
    lda #128
    rts
fractional:
    lda #0
    sta p_quotient
    lda #8
    sta p_bits
divide_bit:
    asl p_quotient
    asl p_remainder
    rol p_remainder+1
    bcs subtract
    lda p_remainder+1
    cmp p_denominator+1
    bcc next
    bne subtract
    lda p_remainder
    cmp p_denominator
    bcc next
subtract:
    sec
    lda p_remainder
    sbc p_denominator
    sta p_remainder
    lda p_remainder+1
    sbc p_denominator+1
    sta p_remainder+1
    inc p_quotient
next:
    dec p_bits
    bne divide_bit
    lda p_quotient
    lsr
    rts
.endproc

; A elapsed refreshes, capped at8 like the existing actor/player movement.
; A world collision replaces flight with a harmless spark. Player contact
; and lifetime expiry release the slot. Impact age follows displayed refreshes.
.proc projectile_update
    cmp #9
    bcc :+
    lda #8
:
    sta p_ticks
    lda projectile_active
    beq done
    cmp #2
    bne flight
    lda display_valid
    beq done
    lda projectile_seen_state
    cmp #2
    bne done
    lda projectile_impact_age
    cmp #PROJECTILE_IMPACT_REFRESHES
    bcc done
    lda #0
    sta projectile_active
    rts
flight:
    lda player_hp
    beq done
    ldx #3
current:
    lda projectile_x,x
    sta p_candidate,x
    dex
    bpl current
    ; A door can close around an existing projectile between pictures.
    jsr world_clear
    bcc world_hit
    jsr player_contact
    bcs player_hit
    lda p_ticks
    beq done
tick:
    ldx #2
move:
    clc
    lda projectile_x,x
    adc projectile_dx,x
    sta p_candidate,x
    lda projectile_x+1,x
    adc projectile_dx+1,x
    sta p_candidate+1,x
    dex
    dex
    bpl move
    jsr world_clear
    bcc world_hit
    ldx #3
accept:
    lda p_candidate,x
    sta projectile_x,x
    dex
    bpl accept
    jsr player_contact
    bcs player_hit
    inc projectile_age
    lda projectile_age
    cmp #255
    beq expired
    dec p_ticks
    bne tick
done:
    rts
world_hit:
    ; Keep the last accepted position, just outside the contacted surface.
    ; Publication starts the effect clock before any producer can remove it.
    lda #0
    sta projectile_impact_age
    lda #2
    sta projectile_outcome
    sta projectile_active
    rts
player_hit:
    ; Use the source damage captured at launch and clamp at zero.
    lda player_hp
    sec
    sbc projectile_hit_damage
    bcs store_health
    lda #0
store_health:
    sta player_hp
    inc player_hits
    lda #3                  ; Shared enhanced player-damage impact.
    sta attack_sound
    lda #1
    bne stop
expired:
    lda #3
stop:
    sta projectile_outcome
    lda #0
    sta projectile_active
    rts
.endproc

; Collision against the union of two rooms and their corridor, inset by one
; unit. Bounds use Q8.8 inclusive contact for outer walls and closed contact
; for obstacles. The original and east corridor slabs join room interiors.
.proc world_clear
    lda p_candidate+3
    cmp #17
    jcc blocked
    cmp #239
    jcc horizontal
    jne blocked
    lda p_candidate+2
    jne blocked
horizontal:
    ; The east card-room panel uses the same radius-one finite contact test,
    ; with normalX and tangentZ. Contact consumes a bolt before room lookup.
    lda side_door_open
    bne cpu_panel
    lda p_candidate+1
    cmp #175
    bcc cpu_panel
    cmp #177
    bcc side_panel_z
    bne cpu_panel
    lda p_candidate
    bne cpu_panel
side_panel_z:
    lda p_candidate+3
    cmp #63
    bcc cpu_panel
    cmp #97
    jcc blocked
    bne cpu_panel
    lda p_candidate+2
    jeq blocked
cpu_panel:
    ; Test the finite panel before room classification. At z177 its radius
    ; also touches roots just outside the corridor's inset X range.
    lda door_open
    bne passage
    lda p_candidate+3
    cmp #175
    bcc passage
    cmp #177
    bcc panel_x
    bne passage
    lda p_candidate+2
    bne passage
panel_x:
    lda p_candidate+1
    cmp #63
    bcc passage
    cmp #97
    jcc blocked
    bne passage
    lda p_candidate
    jeq blocked
passage:
    lda p_candidate+1
    cmp #127
    bcc original_wing
    ; The side hall joins x127..177 to the card-room interior. Its
    ; tangential inset65..95 keeps the radius-one bolt off both jambs.
    cmp #239
    bcc east_depth
    jne blocked
    lda p_candidate
    jne blocked
east_depth:
    lda p_candidate+3
    cmp #65
    bcc east_room
    cmp #95
    bcc east_clear
    bne east_room
    lda p_candidate+2
    beq east_clear
east_room:
    lda p_candidate+1
    cmp #177
    bcc original_wing
    lda p_candidate+3
    cmp #49
    jcc blocked
    cmp #111
    bcc east_clear
    jne blocked
    lda p_candidate+2
    jne blocked
east_clear:
    sec
    rts
original_wing:
    lda p_candidate+1
    cmp #65
    bcc room
    cmp #95
    jcc corridor
    bne room
    lda p_candidate
    jeq corridor
room:
    lda p_candidate+3
    cmp #127
    bcc first_room
    bne raised_test
    lda p_candidate+2
    beq first_room
raised_test:
    lda p_candidate+3
    cmp #177
    jcc blocked
    lda p_candidate+1
    cmp #49
    jcc blocked
    cmp #143
    bcc diagonal
    jne blocked
    lda p_candidate
    jne blocked
diagonal:
    clc
    lda p_candidate
    adc p_candidate+2
    sta p_sum
    lda p_candidate+1
    adc p_candidate+3
    sta p_sum+1
    lda #0
    adc #0
    cmp #1
    bcc clear
    bne blocked
    lda p_sum+1
    cmp #110                ; x+z <=366, one unit off each diagonal axis
    bcc clear
    bne blocked
    lda p_sum
    beq clear
    bne blocked
first_room:
    lda p_candidate+1
    cmp #17
    bcc blocked
    cmp #127
    bcc first_diagonal
    bne blocked
    lda p_candidate
    bne blocked
first_diagonal:
    clc
    lda p_candidate
    adc p_candidate+2
    sta p_sum
    lda p_candidate+1
    adc p_candidate+3
    bcs blocked
    cmp #238                ; x+z <=238, radius one inside the control-bay chamfer.
    bcc box
    bne blocked
    lda p_sum
    bne blocked
box:
 .if ::PROJECTILE_HEIGHT<=24
    ; Expanded cover rectangle x39..73,z63..97. Exact contact consumes.
    lda p_candidate+1
    cmp #39
    bcc clear
    cmp #73
    bcc box_depth
    bne clear
    lda p_candidate
    bne clear
box_depth:
    lda p_candidate+3
    cmp #63
    bcc clear
    cmp #97
    bcc blocked
    bne clear
    lda p_candidate+2
    beq blocked
    bne clear
 .endif
corridor:
clear:
    sec
    rts
blocked:
    clc
    rts
.endproc

; Inclusive axis-aligned radius5 contact against the current player root.
; Constant world height28 lies inside the body on both floor elevations.
.proc player_contact
    ldx #2
axis:
    sec
    lda p_candidate,x
    sbc player_x,x
    sta p_sum
    lda p_candidate+1,x
    sbc player_x+1,x
    sta p_sum+1
    bcs positive
    sec
    lda #0
    sbc p_sum
    sta p_sum
    lda #0
    sbc p_sum+1
    sta p_sum+1
positive:
    lda p_sum+1
    cmp #PROJECTILE_PLAYER_REACH
    bcc next
    bne miss
    lda p_sum
    bne miss
next:
    dex
    dex
    bpl axis
    sec
    rts
miss:
    clc
    rts
.endproc

; NMI calls this after all PPU work. Main cannot mutate a pending picture.
; Every flight is published before its first movement, so successive impact
; states are separated by an acknowledged flight or reset.
.proc projectile_nmi
    lda display_valid
    beq done
    lda nv_flip
    beq age
    lda projectile_active
    cmp projectile_seen_state
    beq age
    sta projectile_seen_state
    lda #0
    sta projectile_impact_age
    rts
age:
    lda projectile_active
    cmp #2
    bne done
    cmp projectile_seen_state
    bne done
    lda projectile_impact_age
    cmp #$ff
    beq done
    inc projectile_impact_age
done:
    rts
.endproc
