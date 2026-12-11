; Shared damage/pickup/published-shot foreground feedback. Palette commits retain the
; existing dedicated transition refresh; no world drawing is added.
.export damage_flash_update,damage_flash_plan,damage_flash_reset,damage_flash_cancel,damage_palette_upload
.export DAMAGE_FLASH_REFRESHES,DAMAGE_FLASH_COLOR,PICKUP_FLASH_REFRESHES,PICKUP_FLASH_COLOR,SHOT_FLASH_REFRESHES,SHOT_FLASH_COLOR
.export pickup_flash_total,feedback_palette_state
.import pickup_count
.if ::MISSION_ID=1
.import overdrive_collected
.endif
DAMAGE_FLASH_REFRESHES=10
DAMAGE_FLASH_COLOR=$26
PICKUP_FLASH_REFRESHES=10
PICKUP_FLASH_COLOR=$2a
SHOT_FLASH_REFRESHES=6
SHOT_FLASH_COLOR=$27
.if ::MISSION_ID=3
.export COUNTDOWN_FLASH_REFRESHES,COUNTDOWN_FLASH_COLOR,COUNTDOWN_FLASH_PERIOD,countdown_flash_live
.import escape_active,escape_result
COUNTDOWN_FLASH_REFRESHES=6
COUNTDOWN_FLASH_COLOR=$28
COUNTDOWN_FLASH_PERIOD=120
.endif
; Legacy state alias:0 white,1 red,2 green,3 orange; MissionIV also4 yellow.
feedback_palette_state=damage_flash_red

; Every term increments only on a successful collection and resets per mission.
; At most four items exist in one mission, so the sum cannot wrap.
.proc pickup_flash_total
    lda pickup_count
    clc
    adc module_count
.if ::MISSION_ID=1
    adc overdrive_collected
.elseif ::MISSION_ID>=2
    adc keycard_count
.endif
    rts
.endproc

.proc damage_flash_reset
    jsr pickup_flash_total
    sta pickup_flash_seen
    lda player_hits
    sta damage_flash_seen_hits
    lda #0
    sta damage_flash_ticks
    sta pickup_flash_ticks
    sta shot_flash_ticks
.if ::MISSION_ID=3
    sta countdown_flash_ticks
.endif
    lda damage_flash_red
    beq unchanged
    lda #$30
unchanged:
    sta damage_flash_pending
    rts
.endproc

; A newer damage event can cancel queued green/orange/white before the physical
; commit. Red stays highest priority even between planning and upload.
.proc damage_flash_update
    lda display_valid
    bne pending
    jsr damage_flash_reset
pending:
    lda damage_flash_pending
    beq unchanged
    cmp #DAMAGE_FLASH_COLOR
    beq upload
    lda player_hits
    cmp damage_flash_seen_hits
    bne cancelled
    lda damage_flash_pending
    cmp #SHOT_FLASH_COLOR
.if ::MISSION_ID=3
    beq check_pickup
    cmp #COUNTDOWN_FLASH_COLOR
    bne upload
    ; A queued warning cannot outlive escape or replace a newer shot cue.
    jsr countdown_flash_live
    beq cancelled
    lda shot_flash_ticks
    bne cancelled
check_pickup:
.else
    bne upload
.endif
    ; Collection can arrive between planning a lower-priority cue and commit.
    jsr pickup_flash_total
    cmp pickup_flash_seen
    bne cancelled
    lda damage_flash_pending
upload:
    ldx #1
    cmp #DAMAGE_FLASH_COLOR
    beq set_state
    inx
    cmp #PICKUP_FLASH_COLOR
    beq set_state
    inx
    cmp #SHOT_FLASH_COLOR
    beq set_state
.if ::MISSION_ID=3
    inx
    cmp #COUNTDOWN_FLASH_COLOR
    beq set_state
.endif
    ldx #0
set_state:
    stx damage_flash_red
    jsr damage_palette_upload
    lda #0
    sta damage_flash_pending
    sec
    rts
cancelled:
    lda #0
    sta damage_flash_pending
unchanged:
    clc
    rts
.endproc

; Count clocks only once their color is visible. New damage discards an
; active/pending green/orange cue; lower-priority cues are never deferred.
.proc damage_flash_plan
    lda display_valid
    bne damage_event
    jmp damage_flash_reset
damage_event:
    lda player_hits
    cmp damage_flash_seen_hits
    beq pickup_event
    sta damage_flash_seen_hits
    lda #DAMAGE_FLASH_REFRESHES
    sta damage_flash_ticks
pickup_event:
    jsr pickup_flash_total
    cmp pickup_flash_seen
    beq priority
    sta pickup_flash_seen
    lda #PICKUP_FLASH_REFRESHES
    sta pickup_flash_ticks
priority:
    lda damage_flash_ticks
    beq green
    lda #0
    sta pickup_flash_ticks
    sta shot_flash_ticks
.if ::MISSION_ID=3
    sta countdown_flash_ticks
.endif
    lda damage_flash_red
    cmp #1
    bne red
    dec damage_flash_ticks
    bne unchanged
    beq white
red:
    lda #DAMAGE_FLASH_COLOR
    bne schedule
green:
    lda pickup_flash_ticks
    beq yellow
    lda #0
    sta shot_flash_ticks
.if ::MISSION_ID=3
    sta countdown_flash_ticks
.endif
    lda damage_flash_red
    cmp #2
    bne start_green
    dec pickup_flash_ticks
    bne unchanged
    beq white
start_green:
    lda #PICKUP_FLASH_COLOR
    bne schedule
yellow:
    lda shot_flash_ticks
.if ::MISSION_ID=3
    beq countdown
    lda #0
    sta countdown_flash_ticks
.else
    beq white
.endif
    lda damage_flash_red
    cmp #3
    bne start_yellow
    dec shot_flash_ticks
    bne unchanged
    beq white
start_yellow:
    lda #SHOT_FLASH_COLOR
    bne schedule
.if ::MISSION_ID=3
countdown:
    lda countdown_flash_ticks
    beq white
    jsr countdown_flash_live
    bne countdown_active
    sta countdown_flash_ticks ; Inactive/dead/extracted: discard, never defer.
    beq white
countdown_active:
    lda damage_flash_red
    cmp #4
    bne start_countdown
    dec countdown_flash_ticks
    bne unchanged
    beq white
start_countdown:
    lda #COUNTDOWN_FLASH_COLOR
    bne schedule
.endif
white:
    lda damage_flash_red
    beq unchanged
    lda #$30
schedule:
    sta damage_flash_pending
    rts
unchanged:
    lda #0
    sta damage_flash_pending
    rts
.endproc

; A is zero when the independent MissionIV warning is no longer applicable.
.if ::MISSION_ID=3
.proc countdown_flash_live
    lda escape_active
    beq done
    lda escape_result
    bne inactive
    lda player_hp
    rts
inactive:
    lda #0
done:
    rts
.endproc
.endif

; Pause restores white, synchronizes collection/damage counters and clears
; every flash timer. A shot still awaiting its first world publication can
; start a new pulse later; an already displayed picture cannot replay it.
.proc damage_flash_cancel
    jsr damage_flash_reset
    jmp damage_flash_update
.endproc

; A selects the foreground colour for all background and sprite palettes.
; Palette-zero entries stay black. The gameplay palette has one shared white
; foreground, so the same bounded writer restores its exact original bytes.
; Only the transition and pause paths call this while inside vblank.
.proc damage_palette_upload
    tax
    bit PPUSTATUS
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldy #8
palette:
    lda #$0f
    sta PPUDATA
    stx PPUDATA
    stx PPUDATA
    stx PPUDATA
    dey
    bne palette
    ; Leave the PPU address outside palette RAM before restoring scroll.
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
    sta PPUADDR
    sta PPUADDR
    rts
.endproc
