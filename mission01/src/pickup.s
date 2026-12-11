; One stationary geometric health item. Only the producer changes health and
; visibility; NMI consumes pickup_sound without touching this private scratch.
; Call after movement and enemy impact. A fatal impact cannot be resurrected.
;
; Inclusive Q8.8 radius: 2*max(abs(dx),abs(dz)) + min(abs(dx),abs(dz)) <= 20.
; The radius-10 footprint around (64,204) lies wholly inside raised room2:
; X54..74,Z194..214 stays clear of its walls, doorway and diagonal corner.
; Every admitted player/item segment remains on floor8. No pickup can be
; reached from the lower corridor, so this fixed placement needs no Y test.
; The scene generator reads these constants to keep art and collision aligned.
.setcpu "6502"
.import player_hp
.importzp player_x,player_z
.export pickup_reset,pickup_update,pickup_visible,pickup_sound,pickup_count
.export PICKUP_X,PICKUP_Z,PICKUP_RADIUS,PICKUP_FLOOR
.assert player_z=player_x+2,lderror,"Player coordinates must be adjacent"
PICKUP_X=64
PICKUP_Z=204
PICKUP_RADIUS=10
PICKUP_FLOOR=8

.segment "BSS"
pickup_visible: .res 1
pickup_sound: .res 1
pickup_count: .res 1
pk_delta: .res 4
pk_sum: .res 2

.segment "CODE"
.proc pickup_reset
    lda #0
    sta pickup_sound
    sta pickup_count
    lda #1
    sta pickup_visible
    rts
.endproc

.proc pickup_update
    lda pickup_visible
    beq idle
    lda player_hp
    beq idle
    cmp #3
    bcc active
idle:
    rts
active:
    ldx #2
axis:
    lda player_x,x
    sta pk_delta,x
    lda player_x+1,x
    sec
    sbc centers,x
    bpl positive
    eor #$ff
    sta pk_delta+1,x
    lda pk_delta,x
    eor #$ff
    clc
    adc #1
    sta pk_delta,x
    lda pk_delta+1,x
    adc #0
positive:
    sta pk_delta+1,x
    cmp #PICKUP_RADIUS
    bcc next
    bne done
    lda pk_delta,x
    bne done
next:
    dex
    dex
    bpl axis
    ; Select the larger distance without losing the fractional bits.
    ldx #0
    ldy #2
    lda pk_delta+1
    cmp pk_delta+3
    bcc swap
    bne sum
    lda pk_delta
    cmp pk_delta+2
    bcs sum
swap:
    ldx #2
    ldy #0
sum:
    lda pk_delta,x
    asl
    sta pk_sum
    lda pk_delta+1,x
    rol
    sta pk_sum+1
    lda pk_sum
    clc
    adc pk_delta,y
    sta pk_sum
    lda pk_sum+1
    adc pk_delta+1,y
    cmp #(PICKUP_RADIUS*2)
    bcc collect
    bne done
    lda pk_sum
    bne done
collect:
    inc player_hp
    inc pickup_count
    lda #0
    sta pickup_visible
    lda #1
    sta pickup_sound
done:
    rts
.endproc

.segment "RODATA"
centers: .byte PICKUP_X,0,PICKUP_Z
