; Mission04 has automatic doors and no card-authorization notice.
; Preserve the shared reset/audio interface without the inactive Mission03
; access-message scheduler or its pulse envelope.
.setcpu "6502"
.export access_reset,access_objective,access_tick,access_capture,access_audio
.export access_seen,access_ticks,access_audio_pending,access_audio_ticks,access_busy
.segment "BSS"
access_seen: .res 1
access_ticks: .res 1
access_audio_pending: .res 1
access_audio_ticks: .res 1
access_busy: .res 1
.segment "CODE"
access_reset:
    lda #0
    sta access_seen
    sta access_ticks
    sta access_audio_pending
    sta access_audio_ticks
    sta access_busy
access_objective:
access_tick:
access_capture:
access_audio:
    rts
