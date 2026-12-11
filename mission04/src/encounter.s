; Mission04 core shutdown and timed extraction. Producer owns world state;
; NMI owns the independent unpaused 60 Hz countdown and resolves the deadline.
.setcpu "6502"
.macpack longbranch
.include "../assets/encounter-ui.inc"
.import player_hp,target_hp,target2_hp,digit_tiles,core_use_pending
.import countdown_flash_ticks
.importzp COUNTDOWN_FLASH_REFRESHES
.importzp player_x,player_z,pressed
.export encounter_reset,encounter_deploy,encounter_update
.export encounter_state,encounter_objective,objective_tiles,objective_offsets
.export escape_active,escape_seconds,escape_subseconds,escape_result
.export escape_exit_request,escape_sound_event,escape_hud_dirty,escape_hud
.export escape_tick,escape_upload,escape_map_digits,ESCAPE_SECONDS
ESCAPE_SECONDS=40
.assert ESCAPE_SECONDS>0 .and ESCAPE_SECONDS<100,error,"Escape HUD supports01..99seconds"

.segment "BSS"
encounter_state: .res 1      ; 0 combat,1 escape,2 extracted,3 defeated,4 briefing.
encounter_objective: .res 1
escape_active: .res 1        ; Producer publishes this last after initialization.
escape_seconds: .res 1       ; NMI-owned binary seconds remaining.
escape_subseconds: .res 1    ; NMI-owned refreshes until next decrement (1..60).
escape_result: .res 1        ; NMI-owned immutable result:0 running,1 timeout,2 exit.
escape_exit_request: .res 1  ; Producer requests exit; NMI arbitrates deadline.
escape_sound_event: .res 1   ; 1 shutdown confirmation,2 restrained warning.
escape_hud_dirty: .res 1
escape_hud: .res ESCAPE_HUD_WIDTH
escape_ones: .res 1

.segment "CODE"
.proc encounter_reset
    lda #0
    sta escape_active
    sta escape_seconds
    sta escape_subseconds
    sta escape_result
    sta escape_exit_request
    sta escape_sound_event
    sta escape_hud_dirty
    sta core_use_pending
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
    lda encounter_state
    cmp #2
    jcs done
    lda player_hp
    jeq system_shutdown
    lda escape_active
    beq combat
    lda escape_result
    cmp #1
    jeq system_shutdown
    cmp #2
    jeq halt_fsi_node
    ; A producer snapshot may request extraction, but cannot decide it won.
    ; The NMI tests timeout first so a stale live position cannot beat zero.
    ldx #4
    jsr inside_rectangle
    bcc escape_label
    lda #1
    sta escape_exit_request
escape_label:
    lda #OBJECTIVE_ACCESS_GRANTED
    sta encounter_objective
    rts
combat:
    ldx #0
    jsr inside_rectangle
    bcc area
    lda target_hp
    ora target2_hp
    beq core_ready
    lda #OBJECTIVE_CARD_REQUIRED
    sta encounter_objective
    rts
core_ready:
    lda #OBJECTIVE_FIND_CARD
    sta encounter_objective
    lda pressed
    bpl done               ; Fresh A edge, already filtered for strafe by NMI.
    jmp activate_core
area:
    ; North rooms first: raised core extends east beyondX128.
    ldx #4
    lda player_z+1
    cmp #176
    bcs label
    dex
    cmp #128
    bcs label
    ldx #0
    lda player_x+1
    cmp #176
    bcs label
    inx
    cmp #128
    bcs label
    inx
label:
    stx encounter_objective
done:
    rts
system_shutdown:
    lda #3
    sta encounter_state
    lda #OBJECTIVE_DEFEATED
    sta encounter_objective
    lda #0
    sta escape_active
    sta escape_sound_event
    sta player_hp
    rts
.endproc

; Source-derived completion feed retains the same four real instructions.
halt_fsi_node:
    lda #2
    sta encounter_state
    lda #OBJECTIVE_COMPLETE
    sta encounter_objective
    lda #0
    sta escape_active
    sta escape_sound_event
    rts

.proc activate_core
    lda #ESCAPE_SECONDS
    sta escape_seconds
    lda #60
    sta escape_subseconds
    lda #0
    sta escape_result
    sta escape_exit_request
    ldx #ESCAPE_HUD_WIDTH-1
copy:
    lda escape_template,x
    sta escape_hud,x
    dex
    bpl copy
    jsr escape_map_digits
    lda #OBJECTIVE_ACCESS_GRANTED
    sta encounter_objective
    lda #1
    sta encounter_state     ; Existing geometry cache invalidates core artwork.
    sta escape_sound_event
    sta escape_hud_dirty
    sta escape_active       ; Publish last: NMI never sees half-initialized clock.
    rts
.endproc

; X selects inclusive Q8.8 rectangle:0 core,4 extraction. Return C=inside.
.proc inside_rectangle
    lda player_x+1
    cmp bounds,x
    bcc outside
    cmp bounds+1,x
    bcc check_z
    bne outside
    lda player_x
    bne outside
check_z:
    lda player_z+1
    cmp bounds+2,x
    bcc outside
    cmp bounds+3,x
    bcc inside
    bne outside
    lda player_z
    bne outside
inside:
    sec
    rts
outside:
    clc
    rts
bounds: .byte 80,112,216,236,208,236,64,96
.endproc

; Runs after every PPU write. Pause parks the NMI and freezes this clock.
; Unlike renderer/control catch-up this does not cap elapsed time at8ticks.
.proc escape_tick
    lda escape_active
    beq done
    lda escape_result
    bne done
    lda player_hp
    beq done
    ; The first tick of each odd remaining second arms one warning. Immediately ticking
    ; below60 prevents repeat requests, including after a pause/resume.
    lda escape_subseconds
    cmp #60
    bne @tick
    lda escape_seconds
    and #1
    beq @tick
    lda #<COUNTDOWN_FLASH_REFRESHES
    sta countdown_flash_ticks
@tick:
    dec escape_subseconds
    bne exit_check
    lda #60
    sta escape_subseconds
    dec escape_seconds
    jsr escape_map_digits
    lda #1
    sta escape_hud_dirty
    lda escape_seconds
    beq expired
    cmp #11
    bcc warning
    lda escape_ones
    cmp #5
    beq warning
    cmp #0
    bne exit_check
warning:
    lda #2
    sta escape_sound_event
exit_check:
    lda escape_exit_request
    beq done
    lda #2
    sta escape_result
    rts
expired:
    lda #1
    sta escape_result       ; Deadline beats a simultaneous extraction request.
done:
    rts
.endproc

; Called only by the producer while inactive, or by NMI after activation.
.proc escape_map_digits
    ldx #0
    lda escape_seconds
split:
    cmp #10
    bcc mapped
    sec
    sbc #10
    inx
    bne split
mapped:
    sta escape_ones
    tay
    lda digit_tiles,x
    sta escape_hud+ESCAPE_HUD_DIGIT
    lda digit_tiles,y
    sta escape_hud+ESCAPE_HUD_DIGIT+1
    rts
.endproc

; A changed clock gets a dedicated short vblank, not extra work on top of a
; full world transfer. Both nametables agree before any subsequent flip.
; Return carry set when caller must skip ordinary world uploads this refresh.
.proc escape_upload
    lda escape_hud_dirty
    beq unchanged
    lda #0
    sta escape_hud_dirty
    bit $2002
    ldx #0
bank:
    lda nt_high,x
    sta $2006
    lda #<ESCAPE_HUD_OFFSET
    sta $2006
    ldy #0
cell:
    lda escape_hud,y
    sta $2007
    iny
    cpy #ESCAPE_HUD_WIDTH
    bne cell
    inx
    cpx #2
    bne bank
    sec
    rts
unchanged:
    clc
    rts
nt_high: .byte $20|>ESCAPE_HUD_OFFSET,$28|>ESCAPE_HUD_OFFSET
.endproc

.segment "BANKDATA"
objective_offsets:
    .repeat OBJECTIVE_STATE_COUNT,I
        .byte I*OBJECTIVE_TILE_COUNT
    .endrepeat
objective_tiles: .incbin "../assets/objective-tiles.bin"
escape_template: .incbin "../assets/escape-hud.bin"
