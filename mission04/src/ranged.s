; Each ranged guard has independent preferred-distance hysteresis. The
; decision runs in the producer while its attack machine is chasing.
.setcpu "6502"
.import attack_in_range,attack1_distance_twice
.import actor_pose,actor_phase,actor_stride,actor_moved
.import attack2_in_range,attack_distance_twice
.import actor2_pose,actor2_phase,actor2_stride,actor2_moved

RANGED_STOP_DISTANCE=48
RANGED_RESTART_DISTANCE=64
.assert RANGED_STOP_DISTANCE<RANGED_RESTART_DISTANCE,error,"Range hysteresis requires separate thresholds"
.assert RANGED_RESTART_DISTANCE<=96,error,"Holding must stay within launch eligibility"

; Carry set holds a clear firing position. Both instances use the same
; decision, with separate actor state, sightline routine and distance result.
.macro ranged_guard prepare_name,hold_state,in_range,distance_value,pose,phase,stride,moved
.export prepare_name,hold_state
.segment "BSS"
hold_state: .res 1
.segment "BANKCODE"
.proc prepare_name
    jsr in_range
    bcc approach
    ldx #(RANGED_STOP_DISTANCE*2)
    lda hold_state
    beq distance
    ldx #(RANGED_RESTART_DISTANCE*2)
distance:
    txa
    cmp distance_value+1
    bcc approach
    bne hold
    lda distance_value
    bne approach
hold:
    lda #1
    sta hold_state
    lda #0
    sta pose
    sta phase
    sta stride
    sta stride+1
    sta moved
    sec
    rts
approach:
    lda #0
    sta hold_state
    clc
    rts
.endproc
.endmacro

ranged_guard ranged1_prepare,ranged1_hold,attack_in_range,attack1_distance_twice,actor_pose,actor_phase,actor_stride,actor_moved
ranged_guard ranged_prepare,ranged_hold,attack2_in_range,attack_distance_twice,actor2_pose,actor2_phase,actor2_stride,actor2_moved
