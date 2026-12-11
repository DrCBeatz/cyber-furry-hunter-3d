; Pulse-1 weapon cues run after the NMI's final PPU access. A nonlethal
; published hit supplies a short low confirmation; a charged capacitor supplies
; the existing rising ready chirp. An accepted trigger adds a descending
; electrical discharge. Combat danger and world sounds retain priority.
.setcpu "6502"
.macpack longbranch
.importzp display_valid
.import encounter_state,player_hp,attack_sound,hurt_ticks
.import pickup_sound,pickup_ticks,door_ticks,door_restart,pause_audio_ticks
.import enemy_audio_kind,enemy_audio_ticks
.import overdrive_audio_event
.export railgun_ready_capture,railgun_ready_audio
.export railgun_ready_event,railgun_ready_ticks,railgun_ready_busy
.export railgun_hit_event,railgun_feedback_kind

.segment "BSS"
railgun_ready_event: .res 1 ; 1 ready, 2 accepted trigger; consumed or cancelled now.
railgun_ready_ticks: .res 1
railgun_ready_busy: .res 1
railgun_hit_event: .res 1
railgun_feedback_kind: .res 1 ; 0 ready, 1 hit, 2/3 Overdrive, 4 discharge.

.segment "CODE"
; Capture before the other envelopes advance so their final audible refresh
; retains ownership. The cue also checks effects started later in this NMI.
.proc railgun_ready_capture
    lda attack_sound
    ora hurt_ticks
    ora pickup_sound
    ora pickup_ticks
    ora door_ticks
    ora door_restart
    ora pause_audio_ticks
    ora enemy_audio_kind
    ora enemy_audio_ticks
    sta railgun_ready_busy
    rts
.endproc

.segment "PAUSECODE"
.proc railgun_ready_audio
    lda display_valid
    jeq cancel
    lda encounter_state
    cmp #2
    jcs cancel
    lda player_hp
    jeq cancel
    lda railgun_ready_busy
    ora enemy_audio_kind
    ora enemy_audio_ticks
    ora hurt_ticks
    ora pickup_ticks
    ora door_ticks
    ora pause_audio_ticks
    jne cancel
    lda overdrive_audio_event
    beq hit
    clc
    adc #1
    sta railgun_feedback_kind ; 2 activation, 3 expiry.
    lda #0
    sta overdrive_audio_event
    sta railgun_hit_event
    sta railgun_ready_event
    lda #8
    sta railgun_ready_ticks
    lda #$08
    sta $4001
    lda #0
    sta $4003
    jmp envelope
hit:
    lda railgun_feedback_kind
    cmp #2
    bcc hit_event
    cmp #4
    bcs hit_event             ; Discharge is weaker than a published hit.
    lda railgun_ready_ticks
    beq hit_event
    ; Consume weaker cues while this short pickup/expiry cue is playing.
    lda #0
    sta railgun_hit_event
    sta railgun_ready_event
    jmp envelope
hit_event:
    lda railgun_hit_event
    beq ready
    ; A confirmed hit supersedes readiness. Events are consumed this refresh,
    ; so an occupied sound channel never produces a stale confirmation later.
    lda #0
    sta railgun_hit_event
    sta railgun_ready_event
    lda #1
    sta railgun_feedback_kind
    lda #4
    sta railgun_ready_ticks
    lda #$08
    sta $4001
    lda #$20
    sta $4002
    lda #1
    sta $4003               ; Lower $120 period; reset phase once per hit.
    jmp envelope
ready:
    lda railgun_ready_event
    jeq envelope
    cmp #2
    beq start_discharge
    lda #0
    sta railgun_ready_event
    lda railgun_feedback_kind
    beq start_ready
    lda railgun_ready_ticks
    jne envelope            ; Finish a confirmation already in progress.
start_ready:
    lda #0
    sta railgun_feedback_kind
    lda #6
    sta railgun_ready_ticks
    lda #$08
    sta $4001               ; Disable the sweep left by another effect.
    lda #$c0
    sta $4002
    lda #0
    sta $4003               ; Restart phase only when the cue begins.
    jmp envelope
; Lower-bank setup and tables add no persistent state or per-picture work.
; Timer high stays3 for the whole tail: change pitch without resetting phase.
start_discharge:
    lda #0
    sta railgun_ready_event
    lda #4
    sta railgun_feedback_kind
    lda #10
    sta railgun_ready_ticks
    lda #$08
    sta $4001
    lda #$20
    sta $4002
    lda #3
    sta $4003
    jmp envelope
discharge_envelope:
    lda discharge_period,x
    sta $4002
    lda discharge_volume,x
    jmp volume
discharge_period: .byte $f8,$e0,$c8,$b0,$98,$80,$68,$50,$38,$20
discharge_volume: .byte 0,1,1,2,3,4,6,8,10,12
; Mission02 keeps its tight fixed bank free for the firing animation.
.segment "PAUSECODE"
envelope:
    lda railgun_ready_ticks
    beq done
    dec railgun_ready_ticks
    ldx railgun_ready_ticks
    lda railgun_feedback_kind
    beq ready_envelope
    cmp #4
    jeq discharge_envelope
    cmp #2
    bcs overdrive_envelope
    lda hit_period,x
    sta $4002
    lda hit_volume,x
    jmp volume
overdrive_envelope:
    txa
    ldy railgun_feedback_kind
    cpy #3
    bne overdrive_pitch
    eor #7
overdrive_pitch:
    asl
    asl
    asl
    asl
    clc
    adc #$70
    sta $4002
    txa
    jmp volume
ready_envelope:
    lda #$c0
    cpx #3
    bcs pitch
    lda #$90
pitch:
    sta $4002
    lda ready_volume,x
volume:
    ora #$b0
    sta $4000               ; Both envelopes finish at explicit zero volume.
done:
    rts
cancel:
    lda #0
    sta railgun_ready_event
    sta railgun_ready_ticks
    sta railgun_hit_event
    sta railgun_feedback_kind
    sta overdrive_audio_event
    ; The owning effect has already programmed pulse1. Its idle path supplies
    ; silence on the next refresh, so this cancellation leaves the APU alone.
    rts
ready_volume: .byte 0,1,2,1,2,3
hit_period: .byte $60,$50,$38,$20
hit_volume: .byte 0,2,3,4
.endproc
