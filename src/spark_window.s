; Short producer-only calls into spare MMC1 windows. Each helper upper bank
; duplicates the current mission upper bank. The helper lower bank is a runtime
; copy with only actor/AI update code overlaid, so every NMI table, sound routine,
; pause handler and upload routine remains available at its linked address.
; No interrupt is disabled and no gameplay RAM is allocated. NMI does not write
; mapper registers, so the five serial PRG writes cannot be interleaved with
; another MMC1 transaction. A/X are caller-clobbered; trace preserves its result carry.
.setcpu "6502"
.import campaign_write_prg,railgun_trace,draw_world_spark
.export spark_trace_window,spark_draw_window
.if ::MISSION_ID=3
SPARK_HELPER_BANK=14
.else
SPARK_HELPER_BANK=6+::MISSION_ID*4
.endif

.segment "CODE"
.proc spark_trace_window
.if ::MISSION_ID < 2 .or ::MISSION_ID=3
    lda #SPARK_HELPER_BANK
    jsr campaign_write_prg
    jsr railgun_trace
    php
    lda #(::MISSION_ID*4)
    jsr campaign_write_prg
    plp
    rts
.else
    jmp railgun_trace
.endif
.endproc

.proc spark_draw_window
.if ::MISSION_ID < 2 .or ::MISSION_ID=3
    lda #SPARK_HELPER_BANK
    jsr campaign_write_prg
    jsr draw_world_spark
    lda #(::MISSION_ID*4)
    jmp campaign_write_prg
.else
    jmp draw_world_spark
.endif
.endproc
