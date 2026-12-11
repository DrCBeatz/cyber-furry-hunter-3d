; Freeze at the interrupted instruction by parking inside the saved NMI.
; Presentation polls vblank with NMI disabled, so no producer or game clock
; can advance until Start is released and pressed again.
.setcpu "6502"
.importzp buttons_live,nv_pressed,front_bank,noise_ticks,noise_restart
.import hurt_ticks,pickup_ticks,door_ticks,door_restart
.import enemy_audio_kind,enemy_audio_ticks
.import access_audio_ticks
.import railgun_ready_event,railgun_ready_ticks,railgun_ready_busy
.import railgun_hit_event,railgun_feedback_kind
.import escape_sound_event
.import damage_flash_cancel
.export pause_run,pause_active,pause_loop,pause_ready,pause_resume,pause_return
.export pause_audio,pause_audio_ticks,pause_audio_direction
.export pause_pad,pause_previous_pad,pause_ignore_buttons

.segment "BSS"
pause_active: .res 1
pause_pad: .res 1
pause_previous_pad: .res 1
pause_audio_ticks: .res 1
pause_audio_direction: .res 1 ; 0 descending pause cue, 1 ascending resume cue
pause_ignore_buttons: .res 1 ; Held B/Select/Start require release after resume.

.segment "PAUSECODE"
pause_run:
    lda #1
    sta pause_active
    ldx front_bank
    lda pause_control,x
    sta $2000               ; Keep the visible picture, disable nested NMIs.
    bit $2002
    jsr damage_flash_cancel
    ldx #0
    jsr pause_heading
    lda #0
    sta $4015               ; Stop hardware voices and their length counters.
    sta noise_ticks
    sta noise_restart
    sta hurt_ticks
    sta pickup_ticks
    sta door_ticks
    sta door_restart
    sta access_audio_ticks
    sta enemy_audio_kind
    sta enemy_audio_ticks
    sta railgun_ready_event
    sta railgun_ready_ticks
    sta railgun_ready_busy
    sta railgun_hit_event
    sta railgun_feedback_kind
    sta escape_sound_event
    sta pause_audio_direction
    lda #1
    sta $4015               ; Pulse 1 supplies the pause acknowledgement.
    lda #12
    sta pause_audio_ticks
    jsr pause_audio
    lda buttons_live
    sta pause_pad
pause_ready:
pause_loop:
    bit $2002
    bpl pause_loop
    jsr pause_read_pad
    lda pause_previous_pad
    eor #$ff
    and pause_pad
    and #$10
    bne pause_resume
    jsr pause_audio
    jmp pause_loop

pause_resume:
    ldx #16
    jsr pause_heading
    lda #$0f
    sta $4015               ; Future gameplay events can use all four voices.
    lda #1
    sta pause_audio_direction
    lda #12
    sta pause_audio_ticks
    lda pause_pad
    and #$70
    sta pause_ignore_buttons
    lda pause_pad
    and #$8f               ; Keep A as a strafe modifier, consume its use edge.
    sta buttons_live
    lda #0
    sta nv_pressed
    sta pause_active
pause_return:
    rts                     ; Caller clears vblank before restoring normal NMI.

pause_read_pad:
    lda pause_pad
    sta pause_previous_pad
    lda #1
    sta $4016
    lda #0
    sta $4016
    ldx #8
@bit:
    lda $4016
    lsr
    rol pause_pad
    dex
    bne @bit
    rts

; Both strings span row 1, columns 8..23. Only the visible nametable is
; touched, outside the view and objective caches. X chooses the text.
pause_heading:
    ldy front_bank
    lda pause_nametable,y
    sta $2006
    lda #$28
    sta $2006
    ldy #16
@tile:
    lda pause_tiles,x
    sta $2007
    inx
    dey
    bne @tile
    lda #0
    sta $2005
    sta $2005
    rts

; Called after PPU transfers in both the parked and ordinary NMI paths.
; Current effect tails are cancelled on entry. Pending gameplay events are
; preserved, and a short resume cue temporarily owns pulse 1.
pause_audio:
    lda pause_audio_ticks
    beq @done
    dec pause_audio_ticks
    lda pause_audio_ticks
    ora #$b0
    sta $4000
    lda #$08
    sta $4001
    lda #$01
    sta $4003
    lda pause_audio_ticks
    ldx pause_audio_direction
    bne @pitch
    lda #11
    sec
    sbc pause_audio_ticks
@pitch:
    asl
    asl
    asl
    asl
    clc
    adc #$40
    sta $4002
@done:
    rts

pause_control: .byte $00,$12
pause_nametable: .byte $20,$28
pause_tiles: .incbin "../assets/pause-tiles.bin"
