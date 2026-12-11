; Bounded details for the upright RAM board. Its world-space outline receives
; the regular room/door clipping. Detail is permitted only when the camera and
; board share the convex first room and every corner is ahead of the near plane.
; Each detail line is clipped separately, preserving marks on a partial board.
; All marks stay above the rack, whose upper face is Y24.
.setcpu "6502"
.macpack longbranch
.include "../assets/ram-geometry.inc"
.import module_count
.importzp player_z,s_camera_y,m_value,m_den,scene_edge_index
.import scene_vertex_front,scene_vertex_screen_x_lo,scene_vertex_screen_x_hi
.import scene_vertex_screen_y_lo,scene_vertex_screen_y_hi
.import scene_point_camera_x_lo,scene_point_camera_x_hi
.import scene_point_camera_z_lo,scene_point_camera_z_hi
.import project_value,negate_value,clip_screen,emit_clipped_line
.importzp clipped_screen_x1,clipped_screen_y1,clipped_screen_x2,clipped_screen_y2
.export ram_prepare,ram_draw,ram_detail
.export ram_screen_x_lo,ram_screen_x_hi,ram_screen_y_lo,ram_screen_y_hi

.segment "BSS"
ram_detail: .res 1
ram_start: .res 4
ram_delta: .res 4
ram_camera: .res 4
ram_screen_x: .res 2
ram_vertex: .res 1
ram_u: .res 1
ram_last_u: .res 1
ram_edge: .res 1
ram_saved_edge: .res 1
ram_screen_x_lo: .res RAM_DETAIL_POINT_COUNT
ram_screen_x_hi: .res RAM_DETAIL_POINT_COUNT
ram_screen_y_lo: .res RAM_DETAIL_POINT_COUNT
ram_screen_y_hi: .res RAM_DETAIL_POINT_COUNT

.segment "BANKTAIL"
.proc ram_prepare
    lda #0
    sta ram_detail
    lda module_count
    jne done
    lda player_z+1
    cmp #128
    jcs done
    ldx #RAM_BOARD_VERTEX
corner:
    lda scene_vertex_front,x
    jeq done
    inx
    cpx #(RAM_BOARD_VERTEX+4)
    bne corner
    sec
    lda scene_vertex_screen_x_lo+RAM_BOARD_VERTEX+3
    sbc scene_vertex_screen_x_lo+RAM_BOARD_VERTEX
    sta m_value
    lda scene_vertex_screen_x_hi+RAM_BOARD_VERTEX+3
    sbc scene_vertex_screen_x_hi+RAM_BOARD_VERTEX
    sta m_value+1
    bpl width
    jsr negate_value
width:
    lda m_value+1
    bne height
    lda m_value
    cmp #96                ; Twelve pixels in Q3.
    bcc done
height:
    ldx #0
height_side:
    ldy corner_bottom,x
    sec
    lda scene_vertex_screen_y_lo,y
    ldy corner_top,x
    sbc scene_vertex_screen_y_lo,y
    sta m_value
    ldy corner_bottom,x
    lda scene_vertex_screen_y_hi,y
    ldy corner_top,x
    sbc scene_vertex_screen_y_hi,y
    bne side_ok
    lda m_value
    cmp #24                ; Three pixels at both ends of the board.
    bcc done
side_ok:
    inx
    cpx #2
    bne height_side
    inc ram_detail
done:
    rts
corner_bottom: .byte RAM_BOARD_VERTEX,RAM_BOARD_VERTEX+3
corner_top: .byte RAM_BOARD_VERTEX+1,RAM_BOARD_VERTEX+2
.endproc

.segment "CODE"
.proc ram_draw
    lda ram_detail
    jne active
    rts
active:
    lda scene_edge_index
    sta ram_saved_edge
    lda #255               ; Detail edges are outside the world edge array.
    sta scene_edge_index
    ; Cache the two horizontal camera-space endpoints. Linear interpolation
    ; happens before division, preserving the plane's perspective.
    .repeat 2,I
        .if I=0
            lda scene_point_camera_x_lo+RAM_BOARD_POINT
            sta ram_start
            lda scene_point_camera_x_hi+RAM_BOARD_POINT
            sta ram_start+1
            sec
            lda scene_point_camera_x_lo+RAM_BOARD_POINT+1
            sbc ram_start
            sta ram_delta
            lda scene_point_camera_x_hi+RAM_BOARD_POINT+1
            sbc ram_start+1
            sta ram_delta+1
        .else
            lda scene_point_camera_z_lo+RAM_BOARD_POINT
            sta ram_start+2
            lda scene_point_camera_z_hi+RAM_BOARD_POINT
            sta ram_start+3
            sec
            lda scene_point_camera_z_lo+RAM_BOARD_POINT+1
            sbc ram_start+2
            sta ram_delta+2
            lda scene_point_camera_z_hi+RAM_BOARD_POINT+1
            sbc ram_start+3
            sta ram_delta+3
        .endif
    .endrepeat
    lda #255
    sta ram_last_u
    lda #0
    sta ram_vertex
point:
    ldx ram_vertex
    lda ram_point_u,x
    cmp ram_last_u
    jeq height
    sta ram_u
    sta ram_last_u
    ldx #0
axis:
    lda #0
    sta ram_camera,x
    sta ram_camera+1,x
    ldy ram_u
multiply:
    clc
    lda ram_camera,x
    adc ram_delta,x
    sta ram_camera,x
    lda ram_camera+1,x
    adc ram_delta+1,x
    sta ram_camera+1,x
    dey
    bne multiply
    clc
    lda ram_camera,x
    adc #4
    sta ram_camera,x
    lda ram_camera+1,x
    adc #0
    sta ram_camera+1,x
    .repeat 3
        lda ram_camera+1,x
        cmp #$80
        ror ram_camera+1,x
        ror ram_camera,x
    .endrepeat
    clc
    lda ram_camera,x
    adc ram_start,x
    sta ram_camera,x
    lda ram_camera+1,x
    adc ram_start+1,x
    sta ram_camera+1,x
    inx
    inx
    cpx #4
    bne axis
    jsr depth
    lda ram_camera
    sta m_value
    lda ram_camera+1
    sta m_value+1
    jsr project_value
    lda m_value
    sta ram_screen_x
    lda m_value+1
    sta ram_screen_x+1
height:
    ldx ram_vertex
    lda ram_screen_x
    sta ram_screen_x_lo,x
    lda ram_screen_x+1
    sta ram_screen_x_hi,x
    sec
    lda s_camera_y
    sbc ram_point_y_lo,x
    sta m_value
    lda s_camera_y+1
    sbc ram_point_y_hi,x
    sta m_value+1
    jsr depth
    jsr project_value
    ldx ram_vertex
    lda m_value
    sta ram_screen_y_lo,x
    lda m_value+1
    sta ram_screen_y_hi,x
    inc ram_vertex
    lda ram_vertex
    cmp #RAM_DETAIL_POINT_COUNT
    jne point
    lda #0
    sta ram_edge
line:
    ldx ram_edge
    ldy ram_edges_a,x
    lda ram_screen_x_lo,y
    sta clipped_screen_x1
    lda ram_screen_x_hi,y
    sta clipped_screen_x1+1
    lda ram_screen_y_lo,y
    sta clipped_screen_y1
    lda ram_screen_y_hi,y
    sta clipped_screen_y1+1
    ldy ram_edges_b,x
    lda ram_screen_x_lo,y
    sta clipped_screen_x2
    lda ram_screen_x_hi,y
    sta clipped_screen_x2+1
    lda ram_screen_y_lo,y
    sta clipped_screen_y2
    lda ram_screen_y_hi,y
    sta clipped_screen_y2+1
    jsr clip_screen
    bcc next_line
    jsr emit_clipped_line
next_line:
    inc ram_edge
    lda ram_edge
    cmp #RAM_DETAIL_EDGE_COUNT
    bne line
    lda ram_saved_edge
    sta scene_edge_index
    rts
depth:
    lda ram_camera+2
    sta m_den
    lda ram_camera+3
    sta m_den+1
    rts
.endproc
.include "../assets/ram-details.inc"
