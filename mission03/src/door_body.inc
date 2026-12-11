; Producer-owned automatic doorway; configuration selects X or Z normal.
; Local d_position/d_limits use tangent first, normal second.
; A=actual elapsed refreshes on the pre-movement call; A=0 on the post-move
; proximity/safety call. No PPU/APU access and no NMI-owned scratch.
.setcpu "6502"
.macpack longbranch
.importzp player_x,player_z,figure_visible,figure2_visible
.import actor_x,actor_z,actor2_x,actor2_z
.if DOOR_REQUIRES_KEY
.import keycard_count
.endif
.export door_open,door_close_ticks,seal_airlock,door_update,door_position_legal
.export door_entry_side,door_passed,door_reopen_lock,door_last_distance
.export door_card_required
.assert player_z=player_x+2,lderror,"Door player coordinates must be adjacent"
.assert actor_z=actor_x+2,lderror,"Door actor coordinates must be adjacent"
.assert actor2_z=actor2_x+2,lderror,"Door actor2 coordinates must be adjacent"

DOOR_LEFT=64
DOOR_RIGHT=96
DOOR_PLANE=176
DOOR_DELAY=60
DOOR_PASS_DELAY=30
DOOR_CLEARANCE=6
.segment "BSS"
door_open: .res 1
door_card_required: .res 1    ; Current closed-door sensor needs a credential.
door_close_ticks: .res 1
door_entry_side: .res 1
door_passed: .res 1
door_reopen_lock: .res 1
door_last_distance: .res 2
d_distance: .res 2
d_xdistance: .res 2
d_elapsed: .res 1
d_position: .res 4              ; unsigned Q8.8 x,z
d_limits: .res 4                ; integer minX,maxX,minZ,maxZ
d_radius: .res 1

.segment "BANKCODE"
.proc seal_airlock
    lda #0
    sta door_open
    sta door_card_required
    sta door_close_ticks
    sta d_elapsed
    sta door_entry_side
    sta door_passed
    sta door_reopen_lock
    sta door_last_distance
    sta door_last_distance+1
    rts
.endproc

.proc door_update
    sta d_elapsed
    lda #0
    sta door_card_required
    jsr load_player
    lda door_open
    jne opened
    jsr prepare_near_limits
    jsr inclusive_rectangle
    bcc outside_sensor
 .if ::DOOR_REQUIRES_KEY
    lda keycard_count
    bne authorized
    lda #1
    sta door_card_required
    rts
 .endif
authorized:
    lda door_reopen_lock
    beq open_now
    ; After closing behind the player, proximity alone must not reopen it.
    ; Compare actual position on both pre/post movement calls. Turning or
    ; standing still changes no distance; a renewed approach does.
    jsr measure_distance
    lda d_distance+1
    cmp door_last_distance+1
    bcc open_now
    bne remember
    lda d_distance
    cmp door_last_distance
    bcc open_now
remember:
    lda d_distance
    sta door_last_distance
    lda d_distance+1
    sta door_last_distance+1
    rts
outside_sensor:
    lda #0
    sta door_reopen_lock
    rts
open_now:
    lda #1
    sta door_open
    lda #0
    sta door_passed
    sta door_reopen_lock
    lda player_x+DOOR_NORMAL+1
    cmp #DOOR_PLANE
    lda #0
    rol
    sta door_entry_side
    lda #DOOR_DELAY
    sta door_close_ticks
    rts
opened:
    lda door_passed
    bne passed
    lda door_entry_side
    beq toward_new_room
    lda player_x+DOOR_NORMAL+1
    cmp #(DOOR_PLANE-DOOR_CLEARANCE)
    bcc crossed
    bne waiting
    lda player_x+DOOR_NORMAL
    beq crossed
    bne waiting
 toward_new_room:
    lda player_x+DOOR_NORMAL+1
    cmp #(DOOR_PLANE+DOOR_CLEARANCE)
    bcc waiting
crossed:
    ; The whole body has reached the opposite side. Do not charge the
    ; elapsed pre-crossing interval against this newly started grace period.
    lda #1
    sta door_passed
    lda #DOOR_PASS_DELAY
    sta door_close_ticks
    rts
waiting:
    jsr prepare_hold_limits
    jsr inclusive_rectangle
    bcs hold
    jsr occupied
    bcs hold
    jmp countdown
passed:
    ; Ignore the wide proximity hold after crossing, but keep the physical
    ; opening safe. Turning back through it restarts the short delay.
    jsr occupied
    bcc countdown
    lda #DOOR_PASS_DELAY
    bne set_delay
hold:
    lda #DOOR_DELAY
set_delay:
    sta door_close_ticks
    rts
countdown:
    lda d_elapsed
    beq done                    ; Post-move call never advances the timer.
    cmp door_close_ticks
    bcs close
    sec
    lda door_close_ticks
    sbc d_elapsed
    sta door_close_ticks
    rts
close:
    lda #0
    sta door_open
    sta door_close_ticks
    sta door_passed
    ; Occupancy may have loaded an actor, so restore the player before
    ; measuring the return approach. Outside the sensor no lock is needed.
    jsr load_player
    jsr prepare_near_limits
    jsr inclusive_rectangle
    bcc outside_sensor_far
    lda #1
    sta door_reopen_lock
    jsr measure_distance
    jmp remember
outside_sensor_far:
    lda #0
    sta door_reopen_lock
done:
    rts
.endproc

; Unsigned Q8.8 distance to the finite panel: |z-176| plus X distance to
; [64,96]. Inside either sensor the sum is <=80, with full Q8.8 precision.
; This recognizes forward/backward/strafe approaches without input/yaw tests.
.proc measure_distance
    lda d_position+3
    cmp #DOOR_PLANE
    bcc before
    sec
    lda d_position+2
    sbc #0
    sta d_distance
    lda d_position+3
    sbc #DOOR_PLANE
    sta d_distance+1
    jmp horizontal
before:
    sec
    lda #0
    sbc d_position+2
    sta d_distance
    lda #DOOR_PLANE
    sbc d_position+3
    sta d_distance+1
horizontal:
    lda d_position+1
    cmp #DOOR_LEFT
    bcc left
    cmp #DOOR_RIGHT
    bcs right
    rts
left:
    sec
    lda #0
    sbc d_position
    sta d_xdistance
    lda #DOOR_LEFT
    sbc d_position+1
    sta d_xdistance+1
    jmp sum
right:
    sec
    lda d_position
    sbc #0
    sta d_xdistance
    lda d_position+1
    sbc #DOOR_RIGHT
    sta d_xdistance+1
sum:
    clc
    lda d_distance
    adc d_xdistance
    sta d_distance
    lda d_distance+1
    adc d_xdistance+1
    sta d_distance+1
    rts
.endproc

.proc load_player
    .repeat 4,I
 .if ::DOOR_NORMAL=0
        lda player_x+((I+2) .mod 4)
 .else
        lda player_x+I
 .endif
        sta d_position+I
    .endrepeat
    rts
.endproc

; Select by the loaded player's actual side, independent of facing or input.
; Callers load the player before these helpers; occupied may load actor scratch.
; The exact normal176 seam belongs to the positive side.
.proc prepare_near_limits
    lda d_position+3
    cmp #DOOR_PLANE
    lda #DOOR_NEAR_LOW
    bcc ready
    lda #DOOR_NEAR_HIGH
ready:
    jmp prepare_limits
.endproc

.proc prepare_hold_limits
    lda d_position+3
    cmp #DOOR_PLANE
    lda #DOOR_HOLD_LOW
    bcc ready
    lda #DOOR_HOLD_HIGH
ready:
    jmp prepare_limits
.endproc

; A expands the finite x64..96,z176 segment by an axis-aligned distance.
.proc prepare_limits
    sta d_radius
    sec
    lda #DOOR_LEFT
    sbc d_radius
    sta d_limits
    clc
    lda #DOOR_RIGHT
    adc d_radius
    sta d_limits+1
    sec
    lda #DOOR_PLANE
    sbc d_radius
    sta d_limits+2
    clc
    lda #DOOR_PLANE
    adc d_radius
    sta d_limits+3
    rts
.endproc

; Carry set inside the inclusive sensor rectangle, preserving fractional
; upper bounds: e.g.194+1/256 is outside the near threshold,194 is inside.
.proc inclusive_rectangle
    ldx #2
axis:
    lda d_position+1,x
    cmp d_limits,x
    bcc outside
    cmp d_limits+1,x
    bcc next
    bne outside
    lda d_position,x
    bne outside
next:
    dex
    dex
    bpl axis
    sec
    rts
outside:
    clc
    rts
.endproc

; Carry set only when a body interior intersects the finite panel. Exact
; tangency is legal, matching the existing room/actor collision convention.
.proc strict_rectangle
    ldx #2
axis:
    lda d_position+1,x
    cmp d_limits,x
    bcc outside
    bne upper
    lda d_position,x
    beq outside
upper:
    lda d_position+1,x
    cmp d_limits+1,x
    bcs outside
    dex
    dex
    bpl axis
    sec
    rts
outside:
    clc
    rts
.endproc

.proc occupied
    jsr load_player
    lda #DOOR_CLEARANCE
    jsr prepare_limits
    jsr strict_rectangle
    bcs done
    lda figure_visible
    beq second
    .repeat 4,I
 .if ::DOOR_NORMAL=0
        lda actor_x+((I+2) .mod 4)
 .else
        lda actor_x+I
 .endif
        sta d_position+I
    .endrepeat
    lda #DOOR_ACTOR_CLEARANCE
    jsr prepare_limits
    jsr strict_rectangle
    bcs done
second:
    lda figure2_visible
    beq clear
    .repeat 4,I
 .if ::DOOR_NORMAL=0
        lda actor2_x+((I+2) .mod 4)
 .else
        lda actor2_x+I
 .endif
        sta d_position+I
    .endrepeat
    lda #DOOR_ACTOR_CLEARANCE
    jsr prepare_limits
    jmp strict_rectangle
clear:
    clc
done:
    rts
.endproc

; X is the zero-page base of a candidate Q8.8 x,z. Carry set permits it.
; The rectangle is the finite panel expanded by the player's radius4.
; No scratch allocation/copy is needed in this frequently called gate.
.proc door_position_legal
    lda door_open
    bne legal
    lda $00+DOOR_NORMAL+1,x
    cmp #(DOOR_PLANE-4)
    bcc legal
    bne z_above
    lda $00+DOOR_NORMAL,x
    beq legal
z_above:
    lda $00+DOOR_NORMAL+1,x
    cmp #(DOOR_PLANE+4)
    bcs legal
    lda $00+DOOR_TANGENT+1,x
    cmp #(DOOR_LEFT-4)
    bcc legal
    bne x_above
    lda $00+DOOR_TANGENT,x
    beq legal
x_above:
    lda $00+DOOR_TANGENT+1,x
    cmp #(DOOR_RIGHT+4)
    bcs legal
    clc
    rts
legal:
    sec
    rts
.endproc
