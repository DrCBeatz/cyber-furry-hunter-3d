; One persistent access credential on the guarded side-room floor.
; This is a normal collectible, not an expendable key: later door cycles stay
; authorized until retry/mission restart resets the mission state.
.setcpu "6502"
.import player_hp,encounter_state,pickup_sound
.importzp player_x,player_z,cache_valid
.import access_reset
.export keycard_reset,keycard_update,keycard_count

.segment "BSS"
keycard_count: .res 1

.segment "BANKCODE"
.proc keycard_reset
    lda #0
    sta keycard_count
    jmp access_reset
.endproc

; Inclusive eight-unit Q8.8 square around the card at (224,80).
.proc keycard_update
    lda keycard_count
    bne done
    lda player_hp
    beq done
    lda encounter_state
    cmp #2
    bcs done
    lda player_x+1
    cmp #216
    bcc done
    cmp #232
    bcc depth
    bne done
    lda player_x
    bne done
depth:
    lda player_z+1
    cmp #72
    bcc done
    cmp #88
    bcc collect
    bne done
    lda player_z
    bne done
collect:
    inc keycard_count
    lda #0
    sta cache_valid
    sta cache_valid+1
    lda #1
    sta pickup_sound
done:
    rts
.endproc
