; CPU-door authorization feedback. Producer selects the objective; the NMI
; acknowledges it only when the matching complete world picture is displayed.
.setcpu "6502"
.macpack longbranch
.include "../assets/encounter-ui.inc"
.importzp display_valid,nv_flip
.import encounter_state,encounter_objective,player_hp,keycard_count,door_open
.import pickup_ticks,door_ticks,hurt_ticks,attack_sound,pause_audio_ticks
.import enemy_audio_kind,enemy_audio_ticks,alert_pending_mask
.export access_reset,access_objective,access_tick,access_capture,access_audio
.export access_seen,access_ticks,access_audio_pending,access_audio_ticks
.export access_busy

ACCESS_NOTICE_REFRESHES=120
ACCESS_SOUND_REFRESHES=20
.segment "BSS"
access_seen: .res 1          ; One authorization acknowledgement per deployment.
access_ticks: .res 1         ; Live refreshes since the opening was published.
access_audio_pending: .res 1 ; Wait briefly for higher-priority effects.
access_audio_ticks: .res 1
access_busy: .res 1          ; Ownership before other envelopes advance.

; Always-resident upper bank has room; no work is added before PPU restoration.
.segment "CODE"
.proc access_reset
    lda #0
    sta access_seen
    sta access_ticks
    sta access_audio_pending
    sta access_audio_ticks
    sta access_busy
    rts
.endproc

; Runs after ordinary objective/terminal logic. This cannot postpone using the
; terminal or hide defeat/results; combat warnings occupy their own HUD row.
.proc access_objective
    lda encounter_state
    cmp #2
    bcs done
    lda player_hp
    beq done
    lda encounter_objective
    cmp #OBJECTIVE_USE_NODE
    beq done
    lda keycard_count
    beq done
    lda access_seen
    bne active
    lda door_open
    beq done
    bne show
active:
    lda access_ticks
    beq done
show:
    lda #OBJECTIVE_ACCESS_GRANTED
    sta encounter_objective
done:
    rts
.endproc

; NMI-owned timers; called after the final PPU write. Pause parks the NMI,
; so neither this clock nor a pending event advances while paused.
.proc access_tick
    lda display_valid
    beq cancel
    lda encounter_state
    cmp #2
    bcs cancel
    lda player_hp
    beq cancel
    lda access_seen
    bne countdown
    lda nv_flip
    beq done
    lda encounter_objective
    cmp #OBJECTIVE_ACCESS_GRANTED
    bne done
    lda door_open
    beq done
    lda keycard_count
    beq done
    lda #1
    sta access_seen
    sta access_audio_pending
    lda #ACCESS_NOTICE_REFRESHES
    sta access_ticks
    rts
countdown:
    lda access_ticks
    beq done
    dec access_ticks
    bne done
    ; Do not emit a delayed sound after its notice has expired.
    lda #0
    sta access_audio_pending
done:
    rts
cancel:
    lda #0
    sta access_ticks
    sta access_audio_pending
    sta access_audio_ticks
    rts
.endproc

; Pulse1, after pickup/door and before lower-priority weapon confirmation.
; Their idle path supplies silence, so an inactive cue never steals a voice.
.proc access_capture
    lda pickup_ticks
    ora door_ticks
    ora hurt_ticks
    ora attack_sound
    ora enemy_audio_kind
    ora enemy_audio_ticks
    ora alert_pending_mask
    ora pause_audio_ticks
    sta access_busy
    rts
.endproc

.proc access_audio
    lda display_valid
    beq cancel
    lda encounter_state
    cmp #2
    bcs cancel
    lda player_hp
    beq cancel
    lda access_busy
    ora pickup_ticks
    ora door_ticks
    ora hurt_ticks
    ora attack_sound
    ora enemy_audio_kind
    ora enemy_audio_ticks
    ora alert_pending_mask
    ora pause_audio_ticks
    bne busy
    lda access_audio_pending
    beq envelope
start:
    lda #0
    sta access_audio_pending
    lda #ACCESS_SOUND_REFRESHES
    sta access_audio_ticks
    lda #$08
    sta $4001
    lda #$80
    sta $4002
    lda #$01
    sta $4003
envelope:
    lda access_audio_ticks
    beq done
    dec access_audio_ticks
    lda access_audio_ticks
    beq silent
    cmp #10
    lda #$80               ; First note $180, second note $100: rising interval.
    bcs pitch
    lda #0
pitch:
    sta $4002
    lda access_audio_ticks
    cmp #4
    bcc volume
    lda #5
volume:
    ora #$b0
    sta $4000
done:
    rts
silent:
    lda #$b0
    sta $4000
    rts
busy:
    ; A started cue is spent if interrupted; a waiting cue can still start
    ; within the120-refresh notice. Never overwrite a higher-priority effect.
    lda #0
    sta access_audio_ticks
    rts
cancel:
    lda #0
    sta access_audio_pending
    sta access_audio_ticks
    rts
.endproc
