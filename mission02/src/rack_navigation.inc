; A bounded four-corner route around the storage rack's radius-seven hull.
; Shared exterior half-planes allow a direct approach. Otherwise an adjacent
; safe corner joins the actor's side to the target's side. Opposite-side cases
; choose an end using integer-coordinate distance. Recompute each tick so a moving
; player can change the route without persistent obsolete waypoints.
.export rack_navigation_prepare,rack_goal,rack_detour
.segment "BSS"
rack_points: .res 4
rack_goal: .res 4
rack_detour: .res 1
rack_actor_sides: .res 1
rack_goal_sides: .res 1
rack_sides: .res 1
.assert rack_goal=rack_points+4,lderror,"Navigation classifier requires adjacent actor and goal snapshots"

.segment "CODE"
.proc rack_navigation_prepare
    ldx #3
copy:
    lda actor_x,x
    sta rack_points,x
    lda player_x,x
    sta rack_goal,x
    dex
    bpl copy
    lda #0
    sta rack_detour
    ldy #4
    jsr classify
    bne goal_ready
    ; The player has a smaller body and can stand inside the guard's expanded
    ; clearance rectangle. Project that target onto a reachable exterior side.
    inc rack_detour
    ldx #0
    ldy #0
    lda rack_goal+1
    cmp #69
    bcc project
    iny
    cmp #108
    bcs project
    ldx #2
    iny
    lda rack_goal+3
    cmp #61
    bcc project
    iny
project:
    lda #0
    sta rack_goal,x
    lda exterior,y
    sta rack_goal+1,x
    ldy #4
    jsr classify
goal_ready:
    sta rack_goal_sides
    ldy #0
    jsr classify
    sta rack_actor_sides
    and rack_goal_sides
    bne done
    inc rack_detour
search:
    ldx #0
corner:
    lda corner_sides,x
    and rack_actor_sides
    beq next
    lda corner_sides,x
    and rack_goal_sides
    bne choose
next:
    inx
    cpx #4
    bcc corner
    ; The two points are on opposite cardinal sides. Select the rack end
    ; using their combined integer coordinates, then reuse the corner scan.
    lda rack_actor_sides
    and #10                ; East or west uses the north/south detour.
    beq horizontal
    lda actor_z+1
    clc
    adc rack_goal+3
    bcs south
    cmp #160
    bcc north
south:
    lda #4
    bne preferred
north:
    lda #1
    bne preferred
horizontal:
    lda actor_x+1
    clc
    adc rack_goal+1
    bcs east
    cmp #176
    bcc west
east:
    lda #2
    bne preferred
west:
    lda #8
preferred:
    sta rack_goal_sides
    jmp search
choose:
    lda #0
    sta rack_goal
    sta rack_goal+2
    lda corner_x,x
    sta rack_goal+1
    lda corner_z,x
    sta rack_goal+3
done:
    rts

; Y selects the actor (0) or goal (4). Each bit describes a safe exterior
; half-plane. High-byte comparisons remain conservative at exact contact.
classify:
    lda #0
    sta rack_sides
    lda rack_points+1,y
    cmp #65
    bcc left
    bne right
    lda rack_points,y
    bne z_axis
left:
    lda #8
    bne x_ready
right:
    cmp #111
    bcc z_axis
    lda #2
x_ready:
    sta rack_sides
z_axis:
    lda rack_points+3,y
    cmp #57
    bcc top
    bne bottom
    lda rack_points+2,y
    bne classified
top:
    lda #1
    bne z_ready
bottom:
    cmp #103
    bcc classified
    lda #4
z_ready:
    ora rack_sides
    sta rack_sides
classified:
    lda rack_sides
    rts

exterior: .byte 64,112,56,104
corner_sides: .byte 9,3,6,12
corner_x: .byte 64,112,112,64
corner_z: .byte 56,56,104,104
.endproc
