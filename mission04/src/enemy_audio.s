; Enemy and node effects use triangle after the NMI's final PPU access. Events are
; acknowledged with the displayed picture, before attack_nmi consumes its token.
.setcpu "6502"
.macpack longbranch
.importzp display_valid,nv_flip
.importzp noise_ticks,noise_restart
.importzp figure_visible,figure2_visible
.import encounter_state,kill_count
.import attack_state,attack_outcome,attack_token,attack_seen_token
.import attack2_state,attack2_outcome,attack2_token,attack2_seen_token
.import attack_awake,attack2_awake,attack_sound,hurt_ticks
.import escape_sound_event,pickup_ticks,pickup_sound,door_ticks,door_restart
.import pause_audio_ticks,railgun_ready_ticks,railgun_ready_event
.export enemy_audio,enemy_audio_kind,enemy_audio_ticks,enemy_audio_seen_kills
.export enemy_audio_period,enemy_audio_envelope,enemy_audio_emit,enemy_audio_silence
.export enemy_audio_seen_complete,hurt_audio_start
.export alert_seen_mask,alert_pending_mask,alert_published_mask

.segment "BSS"
enemy_audio_kind: .res 1       ; 0 idle, 1 projectile, 2 death, 3 node, 4 alert, 5 alarm
enemy_audio_ticks: .res 1
enemy_audio_seen_kills: .res 1
enemy_audio_period: .res 2
enemy_audio_seen_complete: .res 1
alert_seen_mask: .res 1       ; Awareness already acknowledged this mission.
alert_pending_mask: .res 1    ; Published alerts waiting for the triangle channel.
alert_published_mask: .res 1  ; Living, aware guards in the last published picture.

.segment "BANKCODE"
.proc enemy_audio
    lda display_valid
    jeq reset
    lda encounter_state
    cmp #2
    jeq completion
    jcs reset
    ; Escape requests are consumed after all visible PPU work. The shutdown
    ; confirmation reuses the node's descending tone; periodic warnings yield
    ; to every active effect and are dropped rather than replayed late.
    lda escape_sound_event
    beq normal
    cmp #1
    beq core_shutdown
    jsr escape_audio_busy
    ora enemy_audio_ticks
    bne discard_warning
    ldx #4
    bne escape_start
core_shutdown:
    lda kill_count           ; A same-picture final kill cannot replay over this cue.
    sta enemy_audio_seen_kills
    ldx #2
escape_start:
    lda #0
    sta escape_sound_event
    jmp start
discard_warning:
    lda #0
    sta escape_sound_event
normal:
    lda enemy_audio_kind
    cmp #5
    bne normal_events
    jsr escape_audio_busy
    beq normal_events
    lda #0                   ; Later effects can also interrupt the warning.
    sta enemy_audio_kind
    sta enemy_audio_ticks
    jmp enemy_audio_silence
normal_events:
    lda nv_flip
    beq alert
    jsr capture_alerts
    lda kill_count
    cmp enemy_audio_seen_kills
    beq launch
    sta enemy_audio_seen_kills
    ldx #1
    jmp start
launch:
    lda attack_state
    cmp #2                   ; First guard's published strike pose.
    bne second_launch
    lda attack_outcome
    cmp #3
    bne second_launch
    lda attack_token
    cmp attack_seen_token
    bne launch_event
second_launch:
    lda attack2_state
    cmp #2                   ; Published strike pose.
    bne alert
    lda attack2_outcome
    cmp #3                   ; A projectile was actually launched.
    bne alert
    lda attack2_token
    cmp attack2_seen_token
    beq alert
launch_event:
    lda enemy_audio_kind
    cmp #4                   ; A shot can replace the lower-priority alert.
    beq launch_start
    cmp #2                   ; A new shot cannot interrupt an enemy shutdown.
    jcs enemy_audio_envelope
launch_start:
    ldx #0
    beq start
alert:
    lda attack_sound
    ora hurt_ticks
    beq available
    lda enemy_audio_kind
    cmp #4
    jne enemy_audio_envelope
    lda #0                   ; Interrupted alerts are spent, never replayed.
    sta enemy_audio_kind
    sta enemy_audio_ticks
    jmp enemy_audio_silence
available:
    lda enemy_audio_kind
    jne enemy_audio_envelope
    lda alert_pending_mask
    jeq enemy_audio_envelope
    ldx #0                   ; Prefer guard one when both awaken together.
    and #1
    bne consume
    inx
consume:
    lda alert_pending_mask
    and clear_guard_bit,x
    sta alert_pending_mask
    ldx #3
    bne start
completion:
    lda #0
    sta alert_pending_mask
    lda enemy_audio_seen_complete
    jne enemy_audio_envelope
    lda nv_flip
    jeq enemy_audio_envelope
    inc enemy_audio_seen_complete
    ldx #2
start:
    lda durations,x
    sta enemy_audio_ticks
    inx
    stx enemy_audio_kind
    dex
    lda start_low,x
    sta enemy_audio_period
    lda start_high,x
    sta enemy_audio_period+1
    lda #$ff                 ; Hold triangle's linear counter during playback.
    sta $4008
    jmp enemy_audio_emit
reset:
    lda #0
    sta enemy_audio_seen_kills
    sta enemy_audio_ticks
    sta enemy_audio_kind
    sta enemy_audio_seen_complete
    sta alert_seen_mask
    sta alert_pending_mask
    sta alert_published_mask
    sta escape_sound_event
    jmp enemy_audio_silence
.endproc

; Pending events count as busy too because their effect starts later in NMI.
.proc escape_audio_busy
    lda attack_sound
    ora hurt_ticks
    ora noise_ticks
    ora pickup_ticks
    ora pickup_sound
    ora door_ticks
    ora door_restart
    ora pause_audio_ticks
    ora railgun_ready_ticks
    ora railgun_ready_event
    rts
.endproc

; Snapshot awareness only when its picture becomes visible. A guard defeated
; before its queued cue starts is removed from the queue at that publication.
.proc capture_alerts
    ldx #0
    lda figure_visible
    beq second
    lda attack_awake
    beq second
    inx
second:
    lda figure2_visible
    beq captured
    lda attack2_awake
    beq captured
    txa
    ora #2
    tax
captured:
    stx alert_published_mask
    lda alert_seen_mask
    eor #$ff
    and alert_published_mask
    ora alert_pending_mask
    and alert_published_mask
    sta alert_pending_mask
    lda alert_seen_mask
    ora alert_published_mask
    sta alert_seen_mask
    rts
.endproc
clear_guard_bit: .byte $fe,$fd

; These routines and parameters remain in the always-resident gameplay bank.
.segment "RODATA"
.proc enemy_audio_envelope
    lda enemy_audio_ticks
    beq enemy_audio_silence
    dec enemy_audio_ticks
    beq expired
    lda enemy_audio_kind
    cmp #4
    bne descending
    lda enemy_audio_ticks
    cmp #6
    bne enemy_audio_emit
    lda #120                 ; Second note rises after six refreshes.
    sta enemy_audio_period
    jmp enemy_audio_emit
descending:
    ldx enemy_audio_kind
    dex
    clc
    lda enemy_audio_period
    adc period_step,x
    sta enemy_audio_period
    bcc enemy_audio_emit
    inc enemy_audio_period+1
    bne enemy_audio_emit
expired:
    lda #0
    sta enemy_audio_kind
    beq enemy_audio_silence
.endproc

enemy_audio_emit:
    lda enemy_audio_period
    sta $400a
    lda enemy_audio_period+1
    sta $400b
    rts
enemy_audio_silence:
    lda #$80
    sta $4008
    rts

durations: .byte 12,24,36,12,8
start_low: .byte 48,192,96,240,128
start_high: .byte 0,0,0,0,1
period_step: .byte 16,24,24,0,0

; A identifies the pending damage cue. Event 3 adds a descending pulse and a
; brief noise impact when the noise channel is available. Player fire wins
; when both occur in the same interrupt or while its burst is still playing.
.proc hurt_audio_start
    cmp #3
    beq melee
    lda #$08
    sta $4005
    lda #$80
    sta $4006
    lda #$02
    sta $4007
    rts
melee:
    lda #$a2                ; Positive timer sweep lowers the pulse pitch.
    sta $4005
    lda #$80
    sta $4006
    lda #0
    sta $4007
    lda noise_ticks
    bne done
    lda #6
    sta noise_ticks
    lda #1
    sta noise_restart
done:
    rts
.endproc
