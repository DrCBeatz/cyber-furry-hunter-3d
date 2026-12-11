; Producer-owned mission progress. Displayed objective and world state are
; committed together by the existing hidden-bank upload schedule.
.setcpu "6502"
.macpack longbranch
.include "../assets/encounter-ui.inc"
.import target_hp,target2_hp,player_hp,module_count
.import keycard_count,door_card_required
.import access_objective
.importzp player_x,player_z,buttons,pressed
.export encounter_reset,encounter_deploy,encounter_update
.export encounter_state,encounter_objective,objective_tiles,objective_offsets

.segment "BSS"
encounter_state: .res 1      ; 0 objectives, 1 node ready, 2 complete, 3 defeated, 4 briefing
encounter_objective: .res 1

.segment "BANKCODE"
.proc encounter_reset
    lda #4
    sta encounter_state
    lda #OBJECTIVE_BRIEFING
    sta encounter_objective
    rts
.endproc

.proc encounter_deploy
    lda encounter_state
    cmp #4
    bne done
    lda #0
    sta encounter_state
    jmp encounter_update
done:
    rts
.endproc

.proc encounter_update
    jsr encounter_progress
    jmp access_objective
.endproc

.proc encounter_progress
    lda encounter_state
    cmp #2
    jcs done                ; Briefing/results freeze until Start.
    lda player_hp
    jeq system_shutdown     ; A fatal hit wins over a simultaneous terminal use.
    lda #0
    sta encounter_state
    lda keycard_count
    bne credential_ready
    lda #OBJECTIVE_FIND_CARD
    ldx door_card_required
    beq card_objective
    lda #OBJECTIVE_CARD_REQUIRED
card_objective:
    sta encounter_objective
    rts
credential_ready:
    lda module_count
    bne guards
    lda #OBJECTIVE_RECOVER_RAM
    sta encounter_objective
    rts
guards:
    lda target_hp
    ora target2_hp
    beq ready
    lda #OBJECTIVE_CLEAR_GUARDS
    sta encounter_objective
    rts
ready:
    lda #1
    sta encounter_state
    lda #OBJECTIVE_REACH_NODE
    sta encounter_objective
    ; Inclusive Q8.8 terminal approach, reaching36units into the room from
    ; its far wall. The prompt and A use share this camera-independent test.
    lda player_x+1
    cmp #76
    bcc done
    cmp #116
    bcc depth
    bne done
    lda player_x
    bne done
depth:
    lda player_z+1
    cmp #204
    bcc done
    cmp #236
    bcc reachable
    bne done
    lda player_z
    bne done
reachable:
    lda #OBJECTIVE_USE_NODE
    sta encounter_objective
    lda pressed
    and #$80
    beq done
    lda buttons
    and #3
    bne done                ; A plus left/right remains strafing.
halt_fsi_node:
    lda #2
    sta encounter_state
    lda #OBJECTIVE_COMPLETE
    sta encounter_objective
done:
    rts
system_shutdown:
    lda #3
    sta encounter_state
    lda #OBJECTIVE_DEFEATED
    sta encounter_objective
    rts
.endproc

.segment "BANKDATA"
objective_offsets:
    .repeat OBJECTIVE_STATE_COUNT,I
        .byte I*OBJECTIVE_TILE_COUNT
    .endrepeat
objective_tiles: .incbin "../assets/objective-tiles.bin"
