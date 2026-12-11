; Shared power-on presentation and initial display setup.
; NMI remains disabled. Each text row is written during a polled vblank.
.export boot_initialize,boot_begin,boot_finish,boot_wait_vblank,boot_runtime_restore,boot_restored
.export boot_tick,boot_event,boot_pad
.export boot_clear_runtime,boot_chr,read_pad,presentation_palette
.export boot_load_chr,presentation_unpack

; These bytes are temporary aliases before runtime initialization. Clear them
; before returning so they never leak into the gameplay zero-page variables.
boot_tick=$00
boot_event=$01
boot_pad=$02
boot_pointer=$03

.segment "SERVICE"

.proc boot_initialize
    ldy presentation_kind
    cpy #1
    bne completion
    jmp shutdown_run
completion:
    cpy #3
    bne briefing
    jmp completion_run
briefing:
    cpy #2
    bne cold
    jsr boot_clear_runtime
    jmp briefing_run
cold:
    jsr boot_clear_runtime
    sta boot_tick
    sta boot_event
    sta boot_pad
    sta PPUCTRL
    sta PPUMASK
    sta PPUADDR
    sta PPUADDR
    jsr boot_load_chr
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
@palette:
    lda initial_palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @palette
    jsr restore_address
    lda #$20
    sta PPUADDR
    lda #0
    sta PPUADDR
    lda #<boot_nametable
    ldy #>boot_nametable
    jsr presentation_unpack
    jsr boot_wait_vblank
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda #$0e
    sta PPUMASK
    jmp boot_begin
.endproc

; Reboot clears mission state while retaining only the shared service stack.
; The stack page is intentionally excluded from this initializer.
.proc boot_clear_runtime
    lda campaign_mission
    pha
    lda #0
    ldx #0
@clear_ram:
    sta $0000,x
    sta $0200,x
    sta $0300,x
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $0700,x
    .repeat 32,P
        sta $6000+P*256,x
    .endrepeat
    inx
    bne @clear_ram
    pla
    sta campaign_mission
    lda #0
    rts
.endproc

boot_begin:
    jsr boot_wait_vblank
    jsr read_pad
    and #$10
    bne boot_finish
    inc boot_tick
    ldx boot_event
    cpx #BOOT_EVENT_COUNT
    bcs @wait
    lda boot_tick
    cmp boot_event_frames,x
    bne @wait
    lda boot_event_data_lo,x
    sta boot_pointer
    lda boot_event_data_hi,x
    sta boot_pointer+1
    lda boot_event_address_hi,x
    sta PPUADDR
    lda boot_event_address_lo,x
    sta PPUADDR
    ldy #0
@row:
    lda (boot_pointer),y
    sta PPUDATA
    iny
    cpy #32
    bne @row
    inc boot_event
@wait:
    ; Reestablish the complete scroll state each refresh, including those
    ; with no newly revealed line. The feed always uses nametable$2000.
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda boot_tick
    cmp #BOOT_DURATION
    bcc boot_begin

boot_finish:
    jmp briefing_run

; Briefing accepted a fresh Start. Rendering is disabled and A is zero.
; Restore gameplay data before returning to the fixed runtime initializer.
boot_runtime_restore:
    sta PPUADDR
    sta PPUADDR
    ; Gameplay CHR is losslessly packed; each half receives the same 4 KiB.
    ldx campaign_mission
    lda runtime_chr_hi,x
    tay
    lda runtime_chr_lo,x
    jsr presentation_unpack
    ldx campaign_mission
    lda runtime_chr_hi,x
    tay
    lda runtime_chr_lo,x
    jsr presentation_unpack
    ; Briefing colours are presentation-only. Restore every gameplay palette.
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx #0
@palette:
    lda initial_palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @palette
    lda #$20
    jsr load_nametable
    lda #$28
    jsr load_nametable
    jsr boot_load_ram_code
boot_restored:
    jsr read_pad
    pha
    lda #0
    ldx #15
@clear:
    sta $00,x
    dex
    bpl @clear
    pla
    sta presentation_held_pad
    jmp campaign_resume_runtime

; Mission III keeps its infrequent spark routines in unused cartridge RAM.
; This runs after every full state clear, with rendering and NMI disabled.
; Ordinary runtime resets only touch named state and preserve this region.
.export boot_load_ram_code
.proc boot_load_ram_code
    lda campaign_mission
    cmp #2
    bne done
    ldx #0
.if ::MISSION03_SPARK_SIZE/256 > 0
pages:
    .repeat ::MISSION03_SPARK_SIZE/256,P
        lda mission03_spark_code+P*256,x
        sta MISSION03_SPARK_RUN+P*256,x
    .endrepeat
    inx
    bne pages
.endif
.if ::MISSION03_SPARK_SIZE .mod 256 > 0
tail:
    lda mission03_spark_code+(::MISSION03_SPARK_SIZE/256)*256,x
    sta MISSION03_SPARK_RUN+(::MISSION03_SPARK_SIZE/256)*256,x
    inx
    cpx #(::MISSION03_SPARK_SIZE .mod 256)
    bne tail
.endif
done:
    rts
.endproc

.proc boot_wait_vblank
    bit PPUSTATUS
@wait:
    bit PPUSTATUS
    bpl @wait
    rts
.endproc

.proc read_pad
    lda #1
    sta $4016
    lda #0
    sta $4016
    sta boot_pad
    ldx #8
@bit:
    lda $4016
    lsr
    rol boot_pad
    dex
    bne @bit
    lda boot_pad
    rts
.endproc

.proc load_nametable
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx campaign_mission
    lda runtime_nt_hi,x
    tay
    lda runtime_nt_lo,x
    jmp presentation_unpack
.endproc

.proc restore_address
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
    sta PPUADDR
    sta PPUADDR
    rts
.endproc

; Presentation-only count/value RLE. Count0 terminates; runs may cross pages.
; A/Y = source low/high; destination PPUADDR is supplied by the caller.
; Rendering is off during this decoder. $03/$04 are disposable menu scratch.
; Returns A=X=Y=0, matching the original upload loops' palette setup.
.proc presentation_unpack
    sta boot_pointer
    sty boot_pointer+1
    ldy #0
@run:
    lda (boot_pointer),y
    beq @done
    tax
    jsr advance
    lda (boot_pointer),y
    jsr advance
@write:
    sta PPUDATA
    dex
    bne @write
    jmp @run
@done:
    rts
advance:
    inc boot_pointer
    bne :+
    inc boot_pointer+1
:
    rts
.endproc

.proc boot_load_chr
    bit PPUSTATUS
    lda #0
    sta PPUADDR
    sta PPUADDR
    lda #<boot_chr
    ldy #>boot_chr
    jmp presentation_unpack
.endproc
