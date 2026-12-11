; Exact monochrome lines with direction-specific, tile-local stepping.
; Original implementation inspired by the general Elite technique, not copied
; from its source: row Y, bit mask and pattern pointer persist within each tile.
; Pixel coverage preserves the previous directed major-axis half-error rule.
.setcpu "6502"
.macpack longbranch
.export raster_begin,render_line,pattern_buffer,view_buffer
.exportzp pattern_count,raster_overflow,raster_zp_start,raster_zp_end
.exportzp line_x1,line_y1,line_x2,line_y2

.segment "ZEROPAGE"
raster_zp_start:
pattern_count: .res 1
raster_overflow: .res 1
line_x1:
r_x: .res 1
line_y1:
r_y: .res 1
line_x2:
r_x2: .res 1
line_y2:
r_y2: .res 1
r_dx: .res 1
r_dy: .res 1
r_direction: .res 1
r_err: .res 1
r_remaining: .res 1
r_tile: .res 1
r_ptr: .res 2
r_bit: .res 1
; Synthetic overcapacity geometry draws into this private sink rather than
; changing an old tile or branching around every pixel. It is never displayed.
r_sink: .res 8
raster_zp_end:

.segment "BSS"
pattern_buffer: .res 1280
view_buffer: .res 256
.assert <pattern_buffer = 0, lderror, "pattern_buffer must be page aligned"
.assert <view_buffer = 0, lderror, "view_buffer must be page aligned"

.segment "CODE"
.proc raster_begin
    lda #0
    sta pattern_count
    sta raster_overflow
    tax
clear:
    sta pattern_buffer,x
    sta pattern_buffer+256,x
    sta pattern_buffer+512,x
    sta pattern_buffer+768,x
    sta pattern_buffer+1024,x
    sta view_buffer,x
    inx
    bne clear
    rts
.endproc

; Resolve only when entering a different tile. Y retains the pixel row.
.proc acquire_tile
    ldx r_tile
    lda view_buffer,x
    bne have_id
    lda pattern_count
    cmp #160
    bcc allocate
    lda #1
    sta raster_overflow
    lda #<r_sink
    sta r_ptr
    lda #>r_sink
    sta r_ptr+1
    rts
allocate:
    clc
    adc #64
    sta view_buffer,x
    inc pattern_count
have_id:
    sec
    sbc #64
    tax
    asl
    asl
    asl
    sta r_ptr
    txa
    .repeat 5
        lsr
    .endrepeat
    clc
    adc #>pattern_buffer
    sta r_ptr+1
    rts
.endproc

; The caller clips endpoints to 0..127 before calling. Drawing can be streamed
; one line at a time, and each screen tile owns one mutable pattern until reset.
.proc render_line
    lda #0
    sta r_direction
    sec
    lda r_x2
    sbc r_x
    bpl dx_ready
    eor #$ff
    clc
    adc #1
    ldx #1
    stx r_direction
dx_ready:
    sta r_dx
    sec
    lda r_y2
    sbc r_y
    bpl dy_ready
    eor #$ff
    clc
    adc #1
    ldx r_direction
    inx
    inx
    stx r_direction
dy_ready:
    sta r_dy
    lda r_dx
    cmp r_dy
    bcs major_ready
    lda r_dy
major_ready:
    tax
    lsr
    sta r_err
    inx
    stx r_remaining
    ldx r_x
    ldy r_y
    lda tile_x,x
    ora tile_y,y
    sta r_tile
    lda bit_x,x
    sta r_bit
    tya
    and #7
    tay
    jsr acquire_tile
    lda r_dx
    cmp r_dy
    bcc steep
    lda r_direction
    beq x_pp
    cmp #1
    beq x_np
    cmp #2
    beq x_pn
    jmp line_x_nn
x_pp:
    jmp line_x_pp
x_np:
    jmp line_x_np
x_pn:
    jmp line_x_pn
steep:
    lda r_direction
    beq y_pp
    cmp #1
    beq y_np
    cmp #2
    beq y_pn
    jmp line_y_nn
y_pp:
    jmp line_y_pp
y_np:
    jmp line_y_np
y_pn:
    jmp line_y_pn
.endproc

; Update one tile coordinate after an axis boundary. These are slow paths;
; pixels inside a tile need neither coordinate reconstruction nor allocation.
.macro TILE_X_STEP positive
    .if positive
        inc r_tile
    .else
        dec r_tile
    .endif
.endmacro
.macro TILE_Y_STEP positive
    lda r_tile
    .if positive
        clc
        adc #16
    .else
        sec
        sbc #16
    .endif
    sta r_tile
.endmacro
.macro RESET_X positive
    .if positive
        lda #$80
    .else
        lda #1
    .endif
    sta r_bit
.endmacro
.macro RESET_Y positive
    .if positive
        ldy #0
    .else
        ldy #7
    .endif
.endmacro

; Separate shallow/steep and positive/negative paths remove axis/direction
; tests from the inner loop. Both endpoints are drawn, including a point line.
.macro LINE_PATH routine, horizontal, positive_x, positive_y
.proc routine
point:
    lda (r_ptr),y
    ora r_bit
    sta (r_ptr),y
    dec r_remaining
    bne advance
    rts
advance:
    lda r_err
    sec
    .if horizontal
        sbc r_dy
    .else
        sbc r_dx
    .endif
    sta r_err
    bpl major_step
    clc
    .if horizontal
        adc r_dx
    .else
        adc r_dy
    .endif
    sta r_err
    ; Minor-axis step; defer pointer acquisition if it crosses a tile.
    .if horizontal
        .if positive_y
            iny
            cpy #8
            beq minor_cross
        .else
            dey
            bmi minor_cross
        .endif
    .else
        .if positive_x
            lsr r_bit
        .else
            asl r_bit
        .endif
        beq minor_cross
    .endif
major_step:
    .if horizontal
        .if positive_x
            lsr r_bit
        .else
            asl r_bit
        .endif
        bne point
        RESET_X positive_x
        TILE_X_STEP positive_x
    .else
        .if positive_y
            iny
            cpy #8
            bne point
        .else
            dey
            bpl point
        .endif
        RESET_Y positive_y
        TILE_Y_STEP positive_y
    .endif
    jsr acquire_tile
    jmp point
minor_cross:
    .if horizontal
        RESET_Y positive_y
        TILE_Y_STEP positive_y
        .if positive_x
            lsr r_bit
        .else
            asl r_bit
        .endif
        bne acquire
        RESET_X positive_x
        TILE_X_STEP positive_x
    .else
        RESET_X positive_x
        TILE_X_STEP positive_x
        .if positive_y
            iny
            cpy #8
            bne acquire
        .else
            dey
            bpl acquire
        .endif
        RESET_Y positive_y
        TILE_Y_STEP positive_y
    .endif
acquire:
    ; Both coordinates are now final, including a diagonal tile crossing.
    jsr acquire_tile
    jmp point
.endproc
.endmacro

LINE_PATH line_x_pp, 1, 1, 1
LINE_PATH line_x_np, 1, 0, 1
LINE_PATH line_x_pn, 1, 1, 0
LINE_PATH line_x_nn, 1, 0, 0
LINE_PATH line_y_pp, 0, 1, 1
LINE_PATH line_y_np, 0, 0, 1
LINE_PATH line_y_pn, 0, 1, 0
LINE_PATH line_y_nn, 0, 0, 0

.segment "RASTERTABLES"
tile_x:
    .repeat 128,I
        .byte I/8
    .endrepeat
tile_y:
    .repeat 128,I
        .byte (I/8)*16
    .endrepeat
bit_x:
    .repeat 128,I
        .byte $80 >> (I .mod 8)
    .endrepeat
.assert ((<tile_x)+127)<256, lderror, "tile_x indexed read crosses a page"
.assert ((<tile_y)+127)<256, lderror, "tile_y indexed read crosses a page"
.assert ((<bit_x)+127)<256, lderror, "bit_x indexed read crosses a page"
