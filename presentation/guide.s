; Optional pre-mission item guide. All work/data live in the presentation bank.
; No gameplay RAM allocation or world renderer calls. A guide-only NMI clock
; avoids PPUSTATUS polling races; foreground still performs all PPU transfers.
.export guide_run,guide_loop,guide_page,guide_pose,guide_tick,guide_ready
.export guide_previous_pad,guide_show
.export guide_clock,guide_seen_clock,guide_wait_vblank,guide_stop_clock

guide_tick=$00
guide_pose=$01
; $02 pad, $03/$04 RLE pointer, reused from boot.
guide_previous_pad=$05
guide_page=$06
guide_ready=$07
guide_pressed=$09
guide_clock=$0a
guide_seen_clock=$0b

.segment "SERVICE"

guide_run:
    lda #0
    sta briefing_ready
    sta guide_page
    jsr read_pad
    sta guide_previous_pad
    jmp guide_show

guide_show:
    lda #0
    sta PPUCTRL
    sta guide_ready
    sta PPUMASK
    sta guide_clock
    sta guide_seen_clock
    sta guide_tick
    sta guide_pose
    bit PPUSTATUS
    ; Load only unused font slots: 80 tiles at48 and80 tiles at176.
    lda #$03
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx guide_page
    lda guide_chr_a_hi,x
    tay
    lda guide_chr_a_lo,x
    jsr presentation_unpack
    lda #$0b
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx guide_page
    lda guide_chr_b_hi,x
    tay
    lda guide_chr_b_lo,x
    jsr presentation_unpack
    lda #$20
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx guide_page
    lda guide_nt_hi,x
    tay
    lda guide_nt_lo,x
    jsr presentation_unpack
    jsr boot_wait_vblank
    jsr guide_scroll
    lda #$0e
    sta PPUMASK
    lda #1
    sta guide_ready
    lda #GUIDE_PRESENTATION_KIND
    sta presentation_kind
    lda #$80                 ; Background table0; private refresh clock enabled.
    sta PPUCTRL

guide_loop:
    jsr guide_wait_vblank
    inc guide_tick
    lda guide_tick
    cmp #GUIDE_POSE_PERIOD
    bcs :+
    jmp @input
:
    lda #0
    sta guide_tick
    inc guide_pose
    lda guide_pose
    and #(GUIDE_POSE_COUNT-1)
    sta guide_pose
    lda guide_page
    .assert GUIDE_POSE_COUNT=16, error, "Guide page index requires sixteen poses"
    .repeat 4
        asl
    .endrepeat
    ora guide_pose
    tax
    lda guide_pose_lo,x
    sta $03
    lda guide_pose_hi,x
    sta $04
    ldy #0
    ;64 nametable bytes per pose. Eight bounded eight-byte rows stay inside
    ;stock NTSC vblank; the item's pattern bytes were preloaded while blank.
    .repeat 8,ROW
        lda #>($2000+(8+ROW)*32+12)
        sta PPUADDR
        lda #<($2000+(8+ROW)*32+12)
        sta PPUADDR
:
        lda ($03),y
        sta PPUDATA
        iny
        cpy #(ROW+1)*8
        bne :-
    .endrepeat
@input:
    jsr guide_scroll
    jsr read_pad
    tax
    lda guide_previous_pad
    eor #$ff
    and $02
    sta guide_pressed
    stx guide_previous_pad
    and #$40                 ; B returns; do not interpret held Start on return.
    beq :+
    lda #0
    sta guide_ready
    jsr guide_stop_clock
    jmp briefing_run
:
    lda guide_pressed
    and #$10
    beq :+
    lda #0
    sta guide_ready
    jsr guide_stop_clock
    jmp briefing_finish
:
    lda guide_pressed
    and #$03                 ; Right/Left, once per fresh press.
    bne :+
    jmp guide_loop
:
    and #$01
    beq @previous
    inc guide_page
    lda guide_page
    and #3
    sta guide_page
    jmp guide_show
@previous:
    lda guide_page
    sec
    sbc #1
    and #3
    sta guide_page
    jmp guide_show

.proc guide_scroll
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    rts
.endproc

.proc guide_wait_vblank
@wait:
    lda guide_clock
    cmp guide_seen_clock
    beq @wait
    sta guide_seen_clock
    rts
.endproc

.proc guide_stop_clock
    lda #0
    sta PPUCTRL
    sta guide_clock
    sta guide_seen_clock
    lda #2                   ; Ordinary mission briefing, with NMI disabled.
    sta presentation_kind
    rts
.endproc
