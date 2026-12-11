; Stolen RAM cassette mounted above the front of the cover rack. The player
; retrieves it from a reachable rectangle outside the rack's collision volume.
; Bounds include their exact Q8.8 endpoints. Collection works at full health.
.setcpu "6502"
.import player_hp,pickup_sound
.importzp player_x,player_z
.export module_reset,module_update,module_count

.segment "BSS"
module_count: .res 1

.segment "BANKCODE"
.proc module_reset
    lda #0
    sta module_count
    rts
.endproc

.proc module_update
    lda module_count
    bne done
    lda player_hp
    beq done
    lda player_x+1
    cmp #56
    bcc done
    cmp #72
    bcc depth
    bne done
    lda player_x
    bne done
depth:
    lda player_z+1
    cmp #60
    bcc done
    cmp #64
    bcc collect
    bne done
    lda player_z
    bne done
collect:
    inc module_count
    lda #1
    sta pickup_sound
done:
    rts
.endproc
