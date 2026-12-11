; Match full-resolution patterns exactly; misses retain their exact pixels.
; The generic static library is generated without using cube poses.
.setcpu "6502"
.import pattern_buffer,view_buffer
.import scene_vertex_screen_x_lo,scene_vertex_screen_y_lo
.importzp pattern_count
.export hybrid_resolve,slot_map
.exportzp raw_pattern_count,static_match_count,hybrid_zp_start,hybrid_zp_end

.segment "ZEROPAGE"
hybrid_zp_start:
raw_pattern_count: .res 1
static_match_count: .res 1
h_slot: .res 1
h_src: .res 2
h_dst: .res 2
hybrid_zp_end:

; render_scene (including RAM detail drawing) finishes before hybrid_resolve.
; NMI/upload consumers read only final view/pattern buffers, so the finished
; projected X coordinates can hold the160-byte remapping scratch array.
slot_map=scene_vertex_screen_x_lo
.assert scene_vertex_screen_y_lo-scene_vertex_screen_x_lo >= 160, lderror, "Projected X scratch must contain every slot mapping"

.segment "CODE"
.proc hybrid_resolve
    lda pattern_count
    sta raw_pattern_count
    lda #0
    sta pattern_count
    sta static_match_count
    sta h_slot
    lda #<pattern_buffer
    sta h_src
    sta h_dst
    lda #>pattern_buffer
    sta h_src+1
    sta h_dst+1
    lda raw_pattern_count
    bne source
    rts
source:
    ; h = rotate-left-8(h) XOR row; verify all bytes after bucket lookup.
    lda #0
    .repeat 8,I
        ldy #I
        asl
        adc #0
        eor (h_src),y
    .endrepeat
    tax
    lda library_head,x
candidate:
    cmp #$ff
    beq missing
    tax
    .repeat 8,I
        ldy #I
        lda (h_src),y
        cmp .ident(.sprintf("library_row%d",I)),x
        bne next_candidate
    .endrepeat
    lda library_tile_id,x
    ldx h_slot
    sta slot_map,x
    inc static_match_count
    jmp advance
next_candidate:
    lda library_next,x
    jmp candidate
missing:
    ; Ascending source order ensures compaction never overwrites future input.
    lda pattern_count
    clc
    adc #64
    ldx h_slot
    sta slot_map,x
    lda pattern_count
    cmp h_slot
    beq already_in_place
    .repeat 8,I
        ldy #I
        lda (h_src),y
        sta (h_dst),y
    .endrepeat
already_in_place:
    inc pattern_count
    clc
    lda h_dst
    adc #8
    sta h_dst
    bcc advance
    inc h_dst+1
advance:
    clc
    lda h_src
    adc #8
    sta h_src
    bcc source_page_ready
    inc h_src+1
source_page_ready:
    inc h_slot
    lda h_slot
    cmp raw_pattern_count
    beq remap
    jmp source
remap:
    ldx #0
cell:
    lda view_buffer,x
    beq blank
    sec
    sbc #64
    tay
    lda slot_map,y
    sta view_buffer,x
blank:
    inx
    bne cell
    rts
.endproc

.segment "HYBRIDTABLES"
.include "../assets/library.inc"
