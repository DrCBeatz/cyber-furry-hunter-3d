; Encounter prototype: no core component collectible or activation yet.
.setcpu "6502"
.export module_reset,module_update,module_count
.segment "BSS"
module_count: .res 1
.segment "BANKCODE"
.proc module_reset
    lda #1                 ; Inactive collectible sentinel, not recovered inventory.
    sta module_count
    rts
.endproc
module_update:
    rts
