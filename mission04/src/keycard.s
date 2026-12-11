; Encounter prototype: both doors are automatic, with no access credential.
.setcpu "6502"
.import access_reset
.export keycard_reset,keycard_update,keycard_count
.segment "BSS"
keycard_count: .res 1
.segment "BANKCODE"
.proc keycard_reset
    lda #1                 ; Inactive collectible sentinel; doors do not read it.
    sta keycard_count
    jmp access_reset
.endproc
keycard_update:
    rts
