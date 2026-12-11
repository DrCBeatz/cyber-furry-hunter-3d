; Opaque box and walking line figure in the walkable room.
; Legacy box_hidden flag selects box occlusion; rear edges are always culled.
.setcpu "6502"
.macpack longbranch
.include "death.inc"
.include "../assets/encounter-ui.inc"
.import campaign_reset,campaign_enter_presentation
.export runtime_resume
.export core_use_pending,consume_core_use
.import pause_run,pause_audio,pause_ignore_buttons
.import railgun_ready_event,railgun_ready_capture,railgun_ready_audio
.import railgun_ready_ticks,railgun_ready_busy
.import railgun_hit_event,railgun_feedback_kind
.exportzp buttons_live
.export initial_chr,initial_palette,initial_nametable
.import projectile_nmi,projectile_reset,projectile_update,projectile_active,projectile_x,projectile_z
.import render_scene,scene_controls,boot_chungus,view_buffer,pattern_buffer
.import hybrid_resolve,render_line,arm_targeting,combat_fire,draw_world_burst
.import spark_trace_window,spark_draw_window,spark_surface
.import shot_x,shot_z,shot_yaw,target_hp,combat_outcome,kill_count,combat_depth,combat_target
.import actor_reset,actor_update,actor_x,actor_z,actor_pose
.import shot_actor_x,shot_actor_z
.import attack_reset,attack_update,attack_nmi,player_hp,player_hits,attack_state,attack_sound
.import enemy_audio,hurt_audio_start
.import pickup_reset,pickup_update,pickup_visible,pickup_sound
.import module_reset,module_update,module_count
.import keycard_reset,keycard_update,keycard_count
.import access_tick,access_capture,access_audio
.exportzp cache_valid
.export digit_tiles
.import actor2_reset,actor2_update,actor2_x,actor2_z,actor2_pose
.import attack2_reset,attack2_update,attack2_nmi,attack2_state
.import target2_hp,shot_actor2_x,shot_actor2_z
.import encounter_reset,encounter_update,encounter_state,objective_tiles,objective_offsets
.import encounter_deploy,encounter_objective
.import escape_tick,escape_upload
.import seal_airlock,door_update,door_open,shot_door_open
.import side_door_reset,side_door_update,side_door_open,shot_side_door_open
.export display_side_door_open,pending_side_door_open,cached_side_door_open,door_sound_open
.importzp line_x1,line_y1,line_x2,line_y2,scene_edge_index,scene_figure_line_count
.import scene_figure2_line_count
.importzp player_x,player_z,yaw,pattern_count,raster_overflow,raw_pattern_count,static_match_count
.export reset,nmi,nmi_end,producer_begin,producer_geometry,producer_resolve,producer_publish,display_flip
.export shutdown_entry,briefing_entry,completion_entry,enter_presentation_bank
.export shadow0,shadow1,dirty_rows,published_count
.exportzp box_hidden,figure_visible,figure_draw,frame_feedback
.exportzp figure2_visible,figure2_draw
.exportzp shot_pending,shot_cooldown,noise_ticks,noise_restart,display_valid,nv_flip,nv_pressed
.export display_x,display_z,display_yaw,pending_x,pending_z,pending_yaw
.export display_actor_x,display_actor_z,pending_actor_x,pending_actor_z
.export display_actor2_x,display_actor2_z,pending_actor2_x,pending_actor2_z
.export nmi_combat,draw_reticle,producer_overlay,kill_feedback_pending
.export kill_feedback_capture,kill_feedback_size,cached_kill_feedback_size,prepare_patterns
.export railgun_reset,railgun_charge_update,railgun_charge_map,railgun_upload
.exportzp railgun_charge,railgun_charge_uploaded,railgun_charge_bar
.export RAILGUN_RECHARGE_REFRESHES,status_bar_tiles
RAILGUN_RECHARGE_REFRESHES=72
RAILGUN_CHARGE_STEP=RAILGUN_RECHARGE_REFRESHES/3
.assert RAILGUN_CHARGE_STEP*3=RAILGUN_RECHARGE_REFRESHES,error,"Recharge must split into three equal HUD steps"
.assert HUD_BAR_TILE_COUNT=3,error,"Charge upload requires three bar cells"
.export prepare_hud,hud_health,hud_ram,hud_card,hud_guards,hud_warning,warning_tiles
.export hurt_ticks,hurt_audio
.export damage_flash_ticks,damage_flash_seen_hits,damage_flash_red,damage_flash_pending,pickup_flash_ticks,pickup_flash_seen,shot_flash_ticks,countdown_flash_ticks
.export pickup_ticks,pickup_audio
.export display_door_open,pending_door_open,door_ticks,door_audio,door_publish
.export door_restart
.export objective_cached,cached_encounter_state,upload_objective,producer_queue
.exportzp frame_counter,frame_ready,front_bank,back_bank,init_done,dirty_count,buttons,pattern_upload_count
.exportzp pressed
PPUCTRL=$2000
PPUMASK=$2001
PPUSTATUS=$2002
PPUSCROLL=$2005
PPUADDR=$2006
PPUDATA=$2007

.segment "HEADER"
    ; Conventional MMC1: 128 KiB PRG, 8 KiB CHR-RAM and 8 KiB work RAM.
    ; Dynamic line patterns update one bitplane; the other stays zero.
    .byte $4e,$45,$53,$1a,8,0,$10,0,1,0,0,0,0,0,0,0
.segment "ZEROPAGE"
box_hidden: .res 1
figure_visible: .res 1
figure_draw: .res 1
figure2_visible: .res 1
figure2_draw: .res 1
frame_feedback: .res 1
shot_pending: .res 1
shot_cooldown: .res 1
noise_ticks: .res 1
noise_restart: .res 1
display_valid: .res 1
nv_flip: .res 1
nv_pressed: .res 1
cached_figure_draw: .res 2
cached_feedback: .res 2
buttons: .res 1
buttons_live: .res 1
buttons_pending: .res 1
action_edges: .res 1
last_buttons: .res 1
pressed: .res 1
frame_counter: .res 1
last_frame: .res 1
frame_ready: .res 1
front_bank: .res 1
back_bank: .res 1
init_done: .res 1
dirty_count: .res 1
upload_cursor: .res 1
shadow_ptr: .res 2
row_changed: .res 1
row_number: .res 1
upload_phase: .res 1
upload_pattern: .res 1
pattern_upload_count: .res 1
cached_box_hidden: .res 2
cached_figure_visible: .res 2
cached_yaw: .res 2
cached_xlo: .res 2
cached_xhi: .res 2
cached_zlo: .res 2
cached_zhi: .res 2
cache_valid: .res 2
nv_old: .res 1
nv_quota: .res 1
nv_nt_base: .res 1
nv_pattern_base: .res 1
rate_ticks: .res 1
rate_views: .res 1
view_rate: .res 1
railgun_charge: .res 1
railgun_charge_uploaded: .res 1
railgun_charge_bar: .res HUD_BAR_TILE_COUNT

.segment "BSS"
shadow0: .res 256
shadow1: .res 256
dirty_rows: .res 16
published_count: .res 2
display_x: .res 2
display_z: .res 2
display_yaw: .res 1
pending_x: .res 2
pending_z: .res 2
pending_yaw: .res 1
display_actor_x: .res 2
display_actor_z: .res 2
pending_actor_x: .res 2
pending_actor_z: .res 2
cached_actor_xlo: .res 2
cached_actor_xhi: .res 2
cached_actor_zlo: .res 2
cached_actor_zhi: .res 2
cached_actor_pose: .res 2
hud_health: .res HUD_BAR_TILE_COUNT
hud_warning: .res 8
hurt_ticks: .res 1
pickup_ticks: .res 1
cached_pickup_visible: .res 2
display_actor2_x: .res 2
display_actor2_z: .res 2
pending_actor2_x: .res 2
pending_actor2_z: .res 2
cached_actor2_xlo: .res 2
cached_actor2_xhi: .res 2
cached_actor2_zlo: .res 2
cached_actor2_zhi: .res 2
cached_actor2_pose: .res 2
cached_figure2_visible: .res 2
cached_figure2_draw: .res 2
hud_ram: .res 1
hud_card: .res 1
hud_guards: .res 1
controls_ticks: .res 1
controls_elapsed: .res 1
display_door_open: .res 1
pending_door_open: .res 1
display_side_door_open: .res 1
pending_side_door_open: .res 1
cached_side_door_open: .res 2
door_sound_open: .res 1
cached_projectile_active: .res 2
cached_projectile_xlo: .res 2
cached_projectile_xhi: .res 2
cached_projectile_zlo: .res 2
cached_projectile_zhi: .res 2
cached_door_open: .res 2
door_ticks: .res 1
door_restart: .res 1
objective_cached: .res 2
cached_encounter_state: .res 2
cached_module_count: .res 2
kill_feedback_pending: .res 1
kill_feedback_size: .res 1          ; 0 far,16 medium,32 close: latched table offset.
cached_kill_feedback_size: .res 2
core_use_pending: .res 1    ; NMI sets one, producer atomically consumes bit zero.
damage_flash_ticks: .res 1
damage_flash_seen_hits: .res 1
damage_flash_red: .res 1
damage_flash_pending: .res 1 ; Zero means unchanged; otherwise next foreground colour.
pickup_flash_ticks: .res 1
pickup_flash_seen: .res 1
shot_flash_ticks: .res 1
countdown_flash_ticks: .res 1 ; Lowest-priority warning, scheduled by the escape clock.

.segment "CODE"
reset:
    sei
    cld
    ldx #$ff
    txs
    inx
    stx PPUCTRL
    stx PPUMASK
    stx $4010
    stx $4015
    lda #$40
    sta $4017
    ; The common reset bridge has selected this mission and initialized MMC1.
    bit PPUSTATUS
@first:
    bit PPUSTATUS
    bpl @first
    lda #0
@clear:
    ; Clear the stack before the bank1 initializer is called. The remaining
    ; RAM is cleared there while this routine's return address is live.
    sta $0100,x
    inx
    bne @clear
@second:
    bit PPUSTATUS
    bpl @second
    ; All missions share a stopped-world presentation pair. NMI/rendering stay
    ; disabled until the selected runtime has restored CHR, palette and nametables.
    ldy #0                 ; Power-on presentation.
enter_presentation_bank:
    sty $7ff8              ; Shared presentation reason; preserve runtime layout.
    jmp campaign_enter_presentation
runtime_resume:
    ; Briefing accepted a fresh Start. Carry every held button into runtime
    ; input history so deployment cannot also restart the mission or fire.
    sta buttons_live
    sta buttons
    sta last_buttons
    ; A B button carried over from the briefing must be released once.
    and #$40
    sta pause_ignore_buttons
    ; Shared bridge already selected this runtime. Keep all hot code addresses.
    nop
    nop
    nop
    jsr boot_chungus
    jsr arm_targeting
    jsr actor_reset
    jsr actor2_reset
    jsr attack_reset
    jsr attack2_reset
    jsr projectile_reset
    jsr pickup_reset
    jsr module_reset
    jsr keycard_reset
    jsr encounter_reset
    jsr seal_airlock
    jsr side_door_reset
    jsr railgun_reset
    jsr damage_flash_reset
    jsr encounter_deploy
    lda #$0f
    sta $4015
    lda #$30
    sta $400c
    lda #1                 ; Both encounter slots are live after reset.
    sta figure_visible
    sta figure_draw
    sta figure2_visible
    sta figure2_draw
    lda #1
    sta box_hidden
    sta back_bank
    lda #$ff
    sta last_frame
    ; Initial nametables contain the mission heading. Direct deployment
    ; must upload the current room label before each bank's first picture.
    sta objective_cached
    sta objective_cached+1
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    lda #1
    sta init_done
    lda #$80
    sta PPUCTRL
    ; Both left-edge enable bits avoid JSNES coupling the disabled sprite
    ; layer to background clipping. Sprite rendering itself remains off.
    lda #$0e
    sta PPUMASK
main:
    lda frame_ready
    bne main
    lda frame_counter
    cmp last_frame
    beq main
    pha
    sec
    sbc last_frame
    tax
    pla
    sta last_frame
    lda buttons_pending
    sta action_edges
    lda buttons_live
    sta buttons
    lda #0
    sta buttons_pending
    sta upload_cursor
    sta upload_phase
    sta upload_pattern
    lda front_bank
    eor #1
    sta back_bank
consume_core_use:
    ; LSR is one indivisible 6502 instruction. An NMI before it supplies this
    ; picture's use edge; an NMI after it leaves the next edge queued. The
    ; saved processor flags preserve carry across an intervening NMI.
    lsr core_use_pending
    bcc @use_ready
    lda action_edges
    ora #$80
    sta action_edges
@use_ready:
    txa
    sta controls_elapsed
    cmp #9
    bcc producer_begin
    lda #8
producer_begin:
    jsr controls
producer_geometry:
    lda encounter_state
    cmp #2
    bcc @world
    beq completion_entry
    cmp #3
    beq shutdown_entry
    ; Briefing and any invalid state use the full-screen presentation path.
    jmp briefing_entry
@world:
    jsr render_scene
producer_overlay:
    jsr draw_reticle
producer_resolve:
    jsr hybrid_resolve
producer_queue:
    jsr prepare_upload
    jsr prepare_patterns
    jsr prepare_hud
producer_publish:
    lda #1
    sta frame_ready
    jmp main

; Disarm NMI's banked work before switching away from runtime bank0. A pending
; interrupt sees init_done clear and returns without touching the display/APU.
completion_entry:
    ldy #3                 ; Node shutdown and mission results, then briefing.
    bne presentation_entry
shutdown_entry:
    ldy #1                 ; Fatal-hit presentation, then briefing reboot.
    bne presentation_entry
briefing_entry:
    ldy #2                 ; Mission/completion restart directly to briefing.
presentation_entry:
    lda #0
    sta init_done
    sta PPUCTRL
    sta PPUMASK
    sta $4015
    ldx #$ff
    txs
    jmp enter_presentation_bank

; Apply Mission 01 occupancy after the shared combat/actor/attack resets.
; The unused ranged slot is already inactive, with no death pose or kill credit.
; Its shared attack_reset still initializes player health and damage audio.


.proc controls
    pha
    ; A published kill diamond schedules one complete X follow-up picture.
    lda kill_feedback_pending
    beq @feedback_selected
    asl
    clc
    adc #3                 ; 1 -> kill fragments (5), 2 -> wall spark fragments (7).
@feedback_selected:
    sta frame_feedback
    lda #0
    sta kill_feedback_pending
    lda last_buttons
    eor #$ff
    and buttons
    ; A use edges come only from the NMI latch, which checks strafe modifiers
    ; at the actual button transition, even across a slow rendered picture.
    and #$5f               ; A and Select actions use their sampled NMI edges.
    ora action_edges
    sta pressed
    lda buttons
    sta last_buttons
    lda pressed
    and #$10
    beq toggle_box
    lda encounter_state
    cmp #2
    bcc toggle_box         ; Active-world Start belongs to the NMI pause gate.
    cmp #4
    bne restart
    ; A briefing has no gameplay snapshot. Accept shooting only after the
    ; first world picture is published, including a simultaneous Start/B press.
    lda #0
    sta display_valid
    sta shot_pending
    jsr encounter_deploy
    pla
    rts
restart:
    ; Invalidate the old picture first: an interrupt during reset must not
    ; enqueue a shot from the encounter we are discarding.
    lda #0
    sta display_valid
    sta shot_pending
    sta shot_cooldown
    sta noise_ticks
    sta noise_restart
    sta hurt_ticks
    sta pickup_ticks
    sta door_ticks
    sta door_restart
    sta rate_ticks
    sta rate_views
    sta view_rate
    jsr boot_chungus
    jsr arm_targeting
    jsr actor_reset
    jsr actor2_reset
    jsr attack_reset
    jsr attack2_reset
    jsr projectile_reset
    jsr pickup_reset
    jsr module_reset
    jsr keycard_reset
    jsr encounter_reset
    jsr seal_airlock
    jsr side_door_reset
    jsr railgun_reset
    jsr damage_flash_reset
    lda #0
    sta figure_draw
    sta figure2_draw
    pla
    rts
toggle_box:
    lda encounter_state
    cmp #2
    bcc @playing
    lda #0
    sta shot_pending
    pla
    rts
@playing:
    ; Mission03 has no rack; Select does not invalidate the view.
fire:
    lda player_hp
    bne alive
    lda #0
    sta shot_pending
    jsr projectile_reset
    jsr attack_update
    jsr attack2_update
    jsr encounter_update
    pla
    rts
alive:
    lda shot_pending
    beq move
    ; The NMI leaves this single-slot snapshot unchanged while it is pending.
    .repeat 2,I
        lda pending_x+I
        sta shot_x+I
        lda pending_z+I
        sta shot_z+I
        lda pending_actor_x+I
        sta shot_actor_x+I
        lda pending_actor_z+I
        sta shot_actor_z+I
        lda pending_actor2_x+I
        sta shot_actor2_x+I
        lda pending_actor2_z+I
        sta shot_actor2_z+I
    .endrepeat
    lda pending_yaw
    sta shot_yaw
    lda pending_door_open
    sta shot_door_open
    lda pending_side_door_open
    sta shot_side_door_open
    lda #0
    sta shot_pending
    jsr combat_fire
    sta frame_feedback
    jsr kill_feedback_capture
    lda frame_feedback
    cmp #3
    bcs move
    jsr spark_trace_window
    bcc move
    lda #6
    sta frame_feedback
move:
    pla
    sta controls_ticks
    lda controls_elapsed
    jsr door_update
    lda controls_elapsed
    jsr side_door_update
    lda controls_ticks
    jsr scene_controls
    lda controls_ticks
    jsr projectile_update
    jsr attack_update
    bcc second_actor
    lda controls_ticks
    jsr actor_update
second_actor:
    jsr attack2_update
    bcc visibility
    lda controls_ticks
    jsr actor2_update
visibility:
    ; Refresh the sensor after accepted movement, without ticking twice.
    lda #0
    jsr door_update
    lda #0
    jsr side_door_update
    ; Resolve collection after movement and enemy damage. A lethal strike
    ; cannot be undone by an item, and collection never interrupts a warning.
    jsr pickup_update
    jsr module_update
    jsr keycard_update
    ; Collision/AI ownership uses figure_visible. A published death pose can
    ; still draw after that flag is cleared and disappears when its pose expires.
    lda figure_visible
    ldx actor_pose
    cpx #ENEMY_DEATH_POSE
    bne :+
    lda #1
:
    sta figure_draw
    lda figure2_visible
    ldx actor2_pose
    cpx #ENEMY_DEATH_POSE
    bne :+
    lda #1
:
    sta figure2_draw
    jsr encounter_update
    lda encounter_state
    cmp #2
    bcc @done
    lda #0
    sta shot_pending
    sta frame_feedback
    sta projectile_active
@done:
    rts
.endproc

; Four-line reticles distinguish idle, shot, successful hit and target down.
; Kill feedback alone scales with the selected target depth. The first flash
; opens into four outward fragments in its next published picture. This is
; a world-space burst anchored to the defeated actor in this experiment.
; Ordinary reticles remain overlays. Kill phases use the defeated actor
; and the world clipping pass; $fe identifies their submitted fragments.
.proc draw_reticle
    lda #$ff
    sta scene_edge_index
    lda frame_feedback
    cmp #6
    bcc original
    jsr spark_draw_window
    lda #$ff
    sta scene_edge_index
    lda #1                  ; Preserve the original firing reticle.
    bne ordinary
original:
    cmp #4
    bcc ordinary
    jmp draw_world_burst
ordinary:
    cmp #3
    beq hit
    cmp #0
    bne shot
    ldx #0
    beq draw
shot:
    ldx #16
    bne draw
hit:
    ldx #32
    bne draw
draw:
    lda reticle_lines,x
    sta line_x1
    lda reticle_lines+1,x
    sta line_y1
    lda reticle_lines+2,x
    sta line_x2
    lda reticle_lines+3,x
    sta line_y2
    txa
    pha
    jsr render_line
    pla
    clc
    adc #4
    tax
    and #15
    bne draw
    rts
.endproc

; Capture immediately after combat_fire, before AI probes reuse combat_depth.
; Positive Q20 depth's high byte is floor(world depth/16). Only the two kill
; pictures use this state; a later hit/miss must not resize their follow-up.
.proc kill_feedback_capture
    cmp #4
    bne done
    ldx #0
    lda combat_depth+3
    cmp #4
    bcs store
    ldx #16
    cmp #2
    bcs store
    ldx #32
store:
    txa
    ora combat_target          ; low bit identifies the defeated actor.
    sta kill_feedback_size
done:
    rts
.endproc

; Exact pose keys avoid re-uploading an already identical backbuffer. We still
; run projection/rasterization each view, like the atlas comparison. No hashes
; are used to suppress uploads of potentially different pattern data.
.proc prepare_patterns
    lda pattern_count
    sta pattern_upload_count
    ldx back_bank
    lda frame_feedback
    cmp #6
    jcs changed             ; Different shot anchors may share the same phase.
    lda cache_valid,x
    jeq changed
    jsr projectile_cache_matches
    jcc changed
    lda encounter_state
    cmp cached_encounter_state,x
    jne changed
    lda module_count
    cmp cached_module_count,x
    jne changed
    lda door_open
    cmp cached_door_open,x
    jne changed
    lda side_door_open
    cmp cached_side_door_open,x
    jne changed
    lda pickup_visible
    cmp cached_pickup_visible,x
    jne changed
    lda figure2_visible
    cmp cached_figure2_visible,x
    jne changed
    lda figure2_draw
    cmp cached_figure2_draw,x
    jne changed
    lda actor2_x
    cmp cached_actor2_xlo,x
    jne changed
    lda actor2_x+1
    cmp cached_actor2_xhi,x
    jne changed
    lda actor2_z
    cmp cached_actor2_zlo,x
    jne changed
    lda actor2_z+1
    cmp cached_actor2_zhi,x
    jne changed
    lda actor2_pose
    cmp cached_actor2_pose,x
    jne changed
    lda box_hidden
    cmp cached_box_hidden,x
    jne changed
    lda figure_visible
    cmp cached_figure_visible,x
    jne changed
    lda figure_draw
    cmp cached_figure_draw,x
    jne changed
    lda frame_feedback
    cmp cached_feedback,x
    jne changed
    lda kill_feedback_size
    cmp cached_kill_feedback_size,x
    jne changed
    lda yaw
    cmp cached_yaw,x
    jne changed
    lda player_x
    cmp cached_xlo,x
    bne changed
    lda player_x+1
    cmp cached_xhi,x
    bne changed
    lda player_z
    cmp cached_zlo,x
    bne changed
    lda player_z+1
    cmp cached_zhi,x
    bne changed
    lda actor_x
    cmp cached_actor_xlo,x
    bne changed
    lda actor_x+1
    cmp cached_actor_xhi,x
    bne changed
    lda actor_z
    cmp cached_actor_zlo,x
    bne changed
    lda actor_z+1
    cmp cached_actor_zhi,x
    bne changed
    lda actor_pose
    cmp cached_actor_pose,x
    bne changed
    lda #0
    sta pattern_upload_count
    rts
changed:
    jsr projectile_cache_store
    lda door_open
    sta cached_door_open,x
    lda side_door_open
    sta cached_side_door_open,x
    lda encounter_state
    sta cached_encounter_state,x
    lda module_count
    sta cached_module_count,x
    lda figure2_visible
    sta cached_figure2_visible,x
    lda figure2_draw
    sta cached_figure2_draw,x
    lda actor2_x
    sta cached_actor2_xlo,x
    lda actor2_x+1
    sta cached_actor2_xhi,x
    lda actor2_z
    sta cached_actor2_zlo,x
    lda actor2_z+1
    sta cached_actor2_zhi,x
    lda actor2_pose
    sta cached_actor2_pose,x
    lda pickup_visible
    sta cached_pickup_visible,x
    lda box_hidden
    sta cached_box_hidden,x
    lda figure_visible
    sta cached_figure_visible,x
    lda figure_draw
    sta cached_figure_draw,x
    lda frame_feedback
    sta cached_feedback,x
    lda kill_feedback_size
    sta cached_kill_feedback_size,x
    lda yaw
    sta cached_yaw,x
    lda player_x
    sta cached_xlo,x
    lda player_x+1
    sta cached_xhi,x
    lda player_z
    sta cached_zlo,x
    lda player_z+1
    sta cached_zhi,x
    lda actor_x
    sta cached_actor_xlo,x
    lda actor_x+1
    sta cached_actor_xhi,x
    lda actor_z
    sta cached_actor_zlo,x
    lda actor_z+1
    sta cached_actor_zhi,x
    lda actor_pose
    sta cached_actor_pose,x
    lda #1
    sta cache_valid,x
    rts
.endproc

; Compare each row with this backbuffer's last uploaded picture. The shadow
; is updated now; producer cannot run again until every queued row is uploaded.
.proc prepare_upload
    ldx back_bank
    lda shadow_low,x
    sta shadow_ptr
    lda shadow_high,x
    sta shadow_ptr+1
    lda #0
    sta dirty_count
    sta row_number
    tay
row:
    lda #0
    sta row_changed
column:
    lda view_buffer,y
    cmp (shadow_ptr),y
    beq unchanged
    sta (shadow_ptr),y
    lda #1
    sta row_changed
unchanged:
    iny
    tya
    and #15
    bne column
    lda row_changed
    beq next_row
    ldx dirty_count
    lda row_number
    sta dirty_rows,x
    inc dirty_count
next_row:
    inc row_number
    lda row_number
    cmp #16
    bne row
    rts
.endproc

prepare_hud:
    lda player_hp
    asl
    clc
    adc player_hp
    tax
    .repeat HUD_BAR_TILE_COUNT,I
        lda status_bar_tiles+I,x
        sta hud_health+I
    .endrepeat
    ldx #0                  ; Blank warning for a quiet view or a text screen.
    lda encounter_state
    cmp #2
    bcs @copy_warning
    lda frame_feedback
    cmp #3
    bne @kill_feedback
    ldx #HUD_WARNING_HIT
    bne @danger
@kill_feedback:
    cmp #6
    bcs @danger
    cmp #4
    bcc @danger
    ldx #HUD_WARNING_DOWN
@danger:
    ; Counts describe fragments emitted after viewport, doorway and rack
    ; clipping in this exact picture. A hidden guard cannot supply a warning.
    lda figure_visible
    beq @ranged_warning
    lda scene_figure_line_count
    beq @ranged_warning
    lda attack_state
    cmp #1
    bne @ranged_warning
    ldx #HUD_WARNING_INCOMING
    bne @copy_warning       ; Both guards warn before a ranged discharge.
@ranged_warning:
    lda figure2_visible
    beq @copy_warning
    lda scene_figure2_line_count
    beq @copy_warning
    lda attack2_state
    cmp #1
    bne @copy_warning
    ldx #HUD_WARNING_INCOMING
@copy_warning:
    .repeat HUD_WARNING_TILE_COUNT,I
        lda warning_tiles+I,x
        sta hud_warning+I
    .endrepeat
    rts

nmi:
    pha
    lda init_done
    bne @active
    pla
    rti
@active:
    txa
    pha
    tya
    pha
    lda #0
    sta nv_flip
@pad_begin:
    lda buttons_live
    sta nv_old
    lda #1
    sta $4016
    lda #0
    sta $4016
    ldx #8
@pad:
    lda $4016
    lsr
    rol buttons_live
    dex
    bne @pad
    ; Actions held on resume require a release before they can fire again.
    ; Movement may resume immediately. Pause never changes producer scratch.
    lda pause_ignore_buttons
    beq @edges
    and buttons_live
    sta pause_ignore_buttons
    eor #$ff
    and buttons_live
    sta buttons_live
@edges:
    lda nv_old
    eor #$ff
    and buttons_live
    sta nv_pressed
    and #$10
    beq @clock
    lda encounter_state
    cmp #2
    bcs @clock
    lda player_hp
    beq @clock
    lda display_valid
    beq @clock
    ; The interrupted producer and upload job remain on the stack. Resume
    ; restores the heading in its own vblank before ordinary transfers restart.
    jsr railgun_upload
    jsr pause_run
    jmp nmi_finish
@clock:
    inc frame_counter
    inc rate_ticks
    lda rate_ticks
    cmp #60
    bne @latch
    lda #0
    sta rate_ticks
    lda rate_views
    sta view_rate
    lda #0
    sta rate_views
@latch:
    lda nv_pressed
    and #$30
    ora buttons_pending
    sta buttons_pending
    ; Preserve a short use-button press across a slow picture. A pressed with
    ; left/right belongs to strafing and cannot become a deferred terminal use.
    lda nv_pressed
    bpl @actions_ready
    lda buttons_live
    and #3
    bne @actions_ready
    lda #1
    sta core_use_pending
@actions_ready:
    lda damage_flash_pending
    beq @palette_ready
    jsr damage_flash_update
    jmp nmi_finish          ; Palette transitions own a bounded upload refresh.
@palette_ready:
    lda #16
    sta nv_quota
    jsr railgun_upload
    jsr escape_upload
    jcs nmi_finish          ; Live countdown owns this bounded HUD-only refresh.
    lda frame_ready
    jne upload
    jmp nmi_finish
upload:
    bit PPUSTATUS
    ldx back_bank
    lda nt_base,x
    sta nv_nt_base
    lda pattern_base,x
    sta nv_pattern_base
    lda encounter_objective
    cmp objective_cached,x
    jne upload_objective
    lda upload_phase
    jne upload_rows
    lda pattern_upload_count
    bne @patterns_needed
    inc upload_phase
    jmp upload_rows
@patterns_needed:
    ldy upload_pattern
    tya
    and #8
    beq @quota_aligned
    lda #8
    sta nv_quota
@quota_aligned:
    cpy #32
    jcc upload_patterns_0
    cpy #64
    jcc upload_patterns_1
    cpy #96
    jcc upload_patterns_2
    cpy #128
    jcc upload_patterns_3
    jmp upload_patterns_4

; A charge HUD update limits this refresh to eight patterns. If that leaves
; the cursor halfway through a normal batch, the next batch also uses eight
; to restore 16-pattern alignment. No batch crosses its 32-pattern CPU page.
; Separate loops avoid per-pattern dispatch.
.repeat 5,P
.ident(.sprintf("upload_patterns_%d",P)):
    lda pattern_high,y
    ora nv_pattern_base
    sta PPUADDR
    lda pattern_low,y
    sta PPUADDR
    tya
    asl
    asl
    asl
    tax
    .repeat 8,I
        lda pattern_buffer+P*256+I,x
        sta PPUDATA
    .endrepeat
    iny
    cpy pattern_upload_count
    jeq patterns_done
    dec nv_quota
    jne .ident(.sprintf("upload_patterns_%d",P))
    sty upload_pattern
    jmp nmi_finish
.endrepeat
patterns_done:
    sty upload_pattern
    inc upload_phase
    ; Do not combine a full pattern quota with a full nametable quota.
    jmp nmi_finish
upload_rows:
    lda dirty_count
    jeq display_flip
    lda #8
    sta nv_quota
@row:
    ldx upload_cursor
    ldy dirty_rows,x
    lda row_high,y
    ora nv_nt_base
    sta PPUADDR
    lda row_low,y
    sta PPUADDR
    tya
    .repeat 4
        asl
    .endrepeat
    tax
    .repeat 16,I
        lda view_buffer+I,x
        sta PPUDATA
    .endrepeat
    inc upload_cursor
    lda upload_cursor
    cmp dirty_count
    jeq display_flip
    dec nv_quota
    jne @row
    jmp nmi_finish
; An objective change gets its own bounded interrupt on the hidden bank.
; Ordinary views retain the existing pattern/row quota and publication cost.
; The old front bank remains untouched until the entire picture is ready.
upload_objective:
    sta objective_cached,x
    tay
    lda objective_offsets,y
    tay
    lda nv_nt_base
    sta PPUADDR
    lda #<OBJECTIVE_NAMETABLE_OFFSET
    sta PPUADDR
    .repeat OBJECTIVE_TILE_COUNT,I
        lda objective_tiles+I,y
        sta PPUDATA
    .endrepeat
    jmp nmi_finish
display_flip:
    lda #1
    sta nv_flip
    lda nv_nt_base
    ora #>HUD_HEALTH_OFFSET
    sta PPUADDR
    lda #<HUD_HEALTH_OFFSET
    sta PPUADDR
    .repeat HUD_BAR_TILE_COUNT,I
        lda hud_health+I
        sta PPUDATA
    .endrepeat
    ; The encounter-test footer is static: area and combat warnings stay live.
    lda nv_nt_base
    ora #>HUD_WARNING_OFFSET
    sta PPUADDR
    lda #<HUD_WARNING_OFFSET
    sta PPUADDR
    .repeat HUD_WARNING_TILE_COUNT,I
        lda hud_warning+I
        sta PPUDATA
    .endrepeat
    lda back_bank
    sta front_bank
    inc published_count
    bne :+
    inc published_count+1
:
    inc rate_views
    lda #0
    sta frame_ready
nmi_finish:
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    ; Nametable and pattern bank become visible together.
    ldx front_bank
    lda control_value,x
    sta PPUCTRL
    jsr nmi_combat
    jsr pause_audio
    pla
    tay
    pla
    tax
    pla
nmi_end:
    rti
irq:
    rti

; The charge bar is live HUD state. Both nametables receive the same tiles
; before any world flip, even while a slow picture is still being generated.
; The tile lookup is prepared after PPU work. A changed charge bar limits
; this refresh to eight patterns, keeping the longest NMI inside vblank.
; X/Y retain the first two cells across both nametable writes.
; Six bytes change at each charge step. PPU scroll is restored by the
; ordinary nmi_finish path, or by pause_heading when pausing in this interrupt.
.proc railgun_upload
    ldx railgun_charge
    cpx railgun_charge_uploaded
    beq done
    stx railgun_charge_uploaded
    lda #8
    sta nv_quota
    ldy railgun_charge_bar
    ldx railgun_charge_bar+1
    bit PPUSTATUS
    lda #($20 | >HUD_CHARGE_OFFSET)
    sta PPUADDR
    lda #<HUD_CHARGE_OFFSET
    sta PPUADDR
    sty PPUDATA
    stx PPUDATA
    lda railgun_charge_bar+2
    sta PPUDATA
    lda #($28 | >HUD_CHARGE_OFFSET)
    sta PPUADDR
    lda #<HUD_CHARGE_OFFSET
    sta PPUADDR
    sty PPUDATA
    stx PPUDATA
    lda railgun_charge_bar+2
    sta PPUDATA
done:
    rts
.endproc

.proc railgun_reset
    lda #0
    sta shot_cooldown
    sta shot_pending
    sta railgun_ready_event
    sta railgun_ready_ticks
    sta railgun_ready_busy
    sta railgun_hit_event
    sta railgun_feedback_kind
    sta kill_feedback_pending
    sta kill_feedback_size
    sta spark_surface
    lda #3
    sta railgun_charge
    jsr railgun_charge_map
    ; Reset can run in the producer. Invalidate after all three cells exist
    ; so an intervening NMI cannot leave an older bar marked as uploaded.
    lda #$ff
    sta railgun_charge_uploaded
    rts
.endproc

; Compute after the current refresh's trigger decision. The following vblank
; uploads this live bar, independent of the producer's displayed snapshot.
; A pending shot can delay readiness beyond the nominal recharge time.
.proc railgun_charge_update
    ldx #0
    lda shot_cooldown
    cmp #(RAILGUN_CHARGE_STEP*2+1)
    bcs done
    inx
    cmp #(RAILGUN_CHARGE_STEP+1)
    bcs done
    inx
    ora shot_pending
    bne done
    inx
done:
    cpx railgun_charge
    beq unchanged
    stx railgun_charge
    jmp railgun_charge_map
unchanged:
    rts
.endproc

; Mapping runs after the final PPU write, only when the charge level changes.
; Reset also uses it to seed a full bar before the first gameplay picture.
.proc railgun_charge_map
    lda railgun_charge
    asl
    clc
    adc railgun_charge
    tax
    .repeat ::HUD_BAR_TILE_COUNT,I
        lda status_bar_tiles+I,x
        sta railgun_charge_bar+I
    .endrepeat
    rts
.endproc

; No PPU access is allowed below this point in the interrupt. Capturing a
; shot uses the view displayed when the pad was sampled, before any flip.
; The display snapshot is updated only after the old pose has been captured.
.proc nmi_combat
    lda display_valid
    jeq update_display
    lda encounter_state
    cmp #2
    jcs update_display
    lda player_hp
    jeq update_display
    lda shot_cooldown
    beq readiness
    dec shot_cooldown
readiness:
    ; A ready event occurs once, after the previous request has been consumed.
    ; Holding B can spend the new charge immediately in this same interrupt.
    lda shot_cooldown
    ora shot_pending
    bne trigger
    lda railgun_charge
    cmp #3
    beq trigger
    lda #1
    sta railgun_ready_event
trigger:
    lda buttons_live
    and #$40
    beq update_display
    lda shot_pending
    bne update_display
    lda shot_cooldown
    bne update_display
    .repeat 2,I
        lda display_x+I
        sta pending_x+I
        lda display_z+I
        sta pending_z+I
        lda display_actor_x+I
        sta pending_actor_x+I
        lda display_actor_z+I
        sta pending_actor_z+I
        lda display_actor2_x+I
        sta pending_actor2_x+I
        lda display_actor2_z+I
        sta pending_actor2_z+I
    .endrepeat
    lda display_yaw
    sta pending_yaw
    lda display_door_open
    sta pending_door_open
    lda display_side_door_open
    sta pending_side_door_open
    lda #RAILGUN_RECHARGE_REFRESHES
    sta shot_cooldown
    lda #10
    sta noise_ticks
    lda #1
    sta noise_restart
    sta shot_pending
    lda #2                  ; Immediate electrical body, separate from ready.
    sta railgun_ready_event
update_display:
    jsr railgun_charge_update
    lda nv_flip
    beq sound
    ; Only a newly published primary shot result starts orange: miss/blocked,
    ; hit, kill, or wall spark. Idle and burst/spark follow-up pictures do not.
    lda frame_feedback
    beq @no_shot_flash
    cmp #5
    beq @no_shot_flash
    cmp #7
    bcs @no_shot_flash
    lda #SHOT_FLASH_REFRESHES
    sta shot_flash_ticks
@no_shot_flash:
    jsr door_publish
    .repeat 2,I
        lda player_x+I
        sta display_x+I
        lda player_z+I
        sta display_z+I
        lda actor_x+I
        sta display_actor_x+I
        lda actor_z+I
        sta display_actor_z+I
        lda actor2_x+I
        sta display_actor2_x+I
        lda actor2_z+I
        sta display_actor2_z+I
    .endrepeat
    lda yaw
    sta display_yaw
    lda #1
    sta display_valid
sound:
    jsr escape_tick         ; Same independent countdown; arms its two-second cue.
    jsr damage_flash_plan  ; Resolve all feedback priorities after the clock.
    jsr access_tick
    ; A hit cue follows publication of the corresponding world picture.
    lda nv_flip
    beq @feedback_ready
    lda frame_feedback
    cmp #6
    bne @kill_phase
    lda #2
    sta kill_feedback_pending
    bne @feedback_ready
@kill_phase:
    cmp #4
    bne @hit_feedback
    lda #1
    sta kill_feedback_pending
    bne @feedback_ready
@hit_feedback:
    cmp #3
    bne @feedback_ready
    lda #1
    sta railgun_hit_event
@feedback_ready:
    jsr access_capture
    jsr railgun_ready_capture
    jsr enemy_audio
    lda encounter_state
    cmp #2
    bcs @audio
    jsr attack_nmi
    jsr attack2_nmi
    jsr projectile_nmi
@audio:
    jsr hurt_audio
    jsr pickup_audio
    jsr door_audio
    jsr access_audio
    jsr railgun_ready_audio
    lda noise_ticks
    beq silent
    dec noise_ticks
    ldx noise_ticks
    lda noise_volume,x
    sta $400c
    lda noise_period,x
    sta $400e
    lda noise_restart
    beq done
    lda #0
    sta noise_restart
    sta $400f
    rts
silent:
    lda #$30
    sta $400c
done:
    rts
.endproc

.include "../../src/damage_flash.inc"

; Damage uses pulse 2. Melee also requests an impact burst when noise is idle.
; All runtime sound writes remain after the final PPU access in NMI.
.segment "BANKTAIL"
.proc hurt_audio
    lda display_valid
    bne event
    lda #0
    sta attack_sound
    sta hurt_ticks
event:
    lda attack_sound
    beq envelope
    jsr hurt_audio_start
    lda #0
    sta attack_sound
    lda #12
    sta hurt_ticks
envelope:
    lda hurt_ticks
    beq silent
    dec hurt_ticks
    ldx hurt_ticks
    lda hurt_volume,x
    ora #$b0
    sta $4004
    rts
silent:
    lda #$b0
    sta $4004
    rts
.endproc

.segment "CODE"
.proc pickup_audio
    ; A short rising pulse-1 tone can coexist with pulse-2 damage and noise
    ; gunshots. Like the other effects, it runs after the final PPU access.
    lda display_valid
    bne event
    lda #0
    sta pickup_sound
    sta pickup_ticks
event:
    lda pickup_sound
    beq envelope
    lda #0
    sta pickup_sound
    lda #12
    sta pickup_ticks
    lda #$08
    sta $4001
    lda #$40
    sta $4002
    lda #$01
    sta $4003
envelope:
    lda pickup_ticks
    beq silent
    dec pickup_ticks
    ldx pickup_ticks
    lda #$40
    cpx #6
    bcs pitch
    lda #0
pitch:
    sta $4002
    lda hurt_volume,x
    ora #$b0
    sta $4000
    rts
silent:
    lda #$b0
    sta $4000
    rts
.endproc

.segment "BANKCODE"
; Door geometry and transition sound are presented with one published view.
; The pending shot was captured above, before updating this display snapshot.
.proc door_publish
    lda display_valid
    beq snapshot
    lda encounter_state
    cmp #2
    bcs snapshot
    lda door_open
    cmp display_door_open
    bne changed
    lda side_door_open
    cmp display_side_door_open
    beq snapshot
changed:
    sta door_sound_open
    lda #8
    sta door_ticks
    lda #1
    sta door_restart
snapshot:
    lda door_open
    sta display_door_open
    lda side_door_open
    sta display_side_door_open
    rts
.endproc

; A brief mechanical pulse shares pulse1 with the pickup. Pickup wins; damage
; and gunfire retain their own channels. No new work enters the PPU interval.
.proc door_audio
    lda display_valid
    beq cancel_silent
    lda pickup_ticks
    bne cancel
    lda door_ticks
    beq silent
    dec door_ticks
    lda door_restart
    beq envelope
    lda #0
    sta door_restart
    lda #$08
    sta $4001
    lda #$03
    sta $4003
envelope:
    lda door_ticks
    clc
    adc #2
    ora #$b0
    sta $4000
    lda door_ticks
    cmp #4
    lda #0
    rol
    eor door_sound_open
    beq low
    lda #$40
    bne pitch
low:
    lda #$e0
pitch:
    sta $4002
done:
    rts
; Explicitly silence an idle door cue after any shared-channel handoff.
; Constant-volume pulse output persists until explicitly cleared.
cancel_silent:
    lda #0
    sta door_ticks
    sta door_restart
silent:
    lda #$b0
    sta $4000
    rts
cancel:
    ; An active pickup owns pulse 1 and retains its programmed envelope.
    lda #0
    sta door_ticks
    sta door_restart
    rts
.endproc

.segment "BANKDATA"
; Original64-byte reticle table keeps all NMI lookup tables at their accepted
; addresses. Expanded kill variants live after them; moving this prefix can
; introduce indexed page-cross penalties into tightly budgeted PPU uploads.
reticle_lines:
    .byte 60,64,62,64, 66,64,68,64, 64,60,64,62, 64,66,64,68
    .byte 58,64,61,64, 67,64,70,64, 64,58,64,61, 64,67,64,70
    .byte 60,60,62,62, 66,66,68,68, 60,68,62,66, 66,62,68,60
    .byte 64,58,70,64,70,64,64,70,64,70,58,64,58,64,64,58
noise_volume: .byte $30,$31,$32,$33,$34,$36,$3a,$3d,$3f,$3f
noise_period: .byte 12,12,11,10,9,8,12,10,6,1
hurt_volume: .byte 0,1,1,2,3,4,5,6,7,8,9,10
warning_tiles: .incbin "../assets/warning-tiles.bin"
shadow_low: .byte <shadow0,<shadow1
shadow_high: .byte >shadow0,>shadow1
nt_base: .byte $20,$28
pattern_base: .byte $00,$10
control_value: .byte $80,$92
pattern_low:
    .repeat 160,I
        .byte <((64+I)*16)
    .endrepeat
pattern_high:
    .repeat 160,I
        .byte >((64+I)*16)
    .endrepeat
row_low:
    .repeat 16,I
        .byte <($c8+I*32)
    .endrepeat
row_high:
    .repeat 16,I
        .byte >($c8+I*32)
    .endrepeat
digit_tiles: .incbin "../assets/digit-tiles.bin"
state_tiles: .incbin "../assets/state-tiles.bin"
status_bar_tiles: .incbin "../assets/status-bar-tiles.bin"
; Obsolete screen-centered kill tables removed to retain the new audio.
; Earlier NMI lookup-table addresses stay unchanged.

.segment "BOOTDATA"
initial_palette: .incbin "../assets/palette.bin"
initial_nametable:
.if WALKER_PURSUIT
    .incbin "../assets/nametable.bin"
.else
    .incbin "../assets/stationary-nametable.bin"
.endif
initial_chr: .incbin "../assets/chr.bin",0,4096
.segment "VECTORS"
    .word nmi,campaign_reset,irq

; Both backbuffer keys include the live projectile root. Inactive roots have
; no graphical meaning, so compare only the active flag in that case.
.segment "BANKCODE"
.proc projectile_cache_matches
    lda projectile_active
    cmp cached_projectile_active,x
    bne changed
    cmp #0
    beq same
    lda projectile_x
    cmp cached_projectile_xlo,x
    bne changed
    lda projectile_x+1
    cmp cached_projectile_xhi,x
    bne changed
    lda projectile_z
    cmp cached_projectile_zlo,x
    bne changed
    lda projectile_z+1
    cmp cached_projectile_zhi,x
    bne changed
same:
    sec
    rts
changed:
    clc
    rts
.endproc
.proc projectile_cache_store
    lda projectile_active
    sta cached_projectile_active,x
    lda projectile_x
    sta cached_projectile_xlo,x
    lda projectile_x+1
    sta cached_projectile_xhi,x
    lda projectile_z
    sta cached_projectile_zlo,x
    lda projectile_z+1
    sta cached_projectile_zhi,x
    rts
.endproc
