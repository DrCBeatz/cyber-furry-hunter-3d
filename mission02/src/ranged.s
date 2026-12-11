; Raised-room enemy's preferred firing distance. This decision runs at the
; producer boundary while the attack machine is in its chase state.
; The existing exact sightline and doubled distance calculation are shared
; with projectile launch eligibility. NMI never reads or changes this state.
.setcpu "6502"
.import attack2_in_range,attack_distance_twice
.import actor2_pose,actor2_phase,actor2_stride,actor2_moved
.export ranged_prepare,ranged_hold

RANGED_STOP_DISTANCE=48
RANGED_RESTART_DISTANCE=64
.assert RANGED_STOP_DISTANCE<RANGED_RESTART_DISTANCE,error,"Range hysteresis requires separate thresholds"
.assert RANGED_RESTART_DISTANCE<=96,error,"Holding must stay within launch eligibility"

.segment "BSS"
ranged_hold: .res 1

.segment "BANKCODE"
; Carry set means hold position with a clear shot. Holding resets the walk
; gait so an airborne projectile cannot leave the stationary actor mid-step.
; Attack windup/strike/recovery poses are owned by the attack state machine.
.proc ranged_prepare
    jsr attack2_in_range
    bcc approach
    ldx #(RANGED_STOP_DISTANCE*2)
    lda ranged_hold
    beq distance
    ldx #(RANGED_RESTART_DISTANCE*2)
distance:
    txa
    cmp attack_distance_twice+1
    bcc approach
    bne hold
    lda attack_distance_twice
    bne approach
hold:
    lda #1
    sta ranged_hold
    lda #0
    sta actor2_pose
    sta actor2_phase
    sta actor2_stride
    sta actor2_stride+1
    sta actor2_moved
    sec
    rts
approach:
    lda #0
    sta ranged_hold
    clc
    rts
.endproc
