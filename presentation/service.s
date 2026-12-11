; Shared presentation service: execution starts at $8000 with NMI disabled.
; No caller return address survives a whole-window switch. The bridge resumes
; the selected mission at its dedicated initialization continuation.
.setcpu "6502"
PPUCTRL=$2000
PPUMASK=$2001
PPUSTATUS=$2002
PPUSCROLL=$2005
PPUADDR=$2006
PPUDATA=$2007
campaign_mission=$7fff
presentation_kind=$7ff8
presentation_held_pad=$7ff9
REVEAL_PRESENTATION_KIND=4
GUIDE_PRESENTATION_KIND=5
.export REVEAL_PRESENTATION_KIND,GUIDE_PRESENTATION_KIND
.include "bridge-addresses.inc"
.include "ram-code-constants.inc"
.segment "SERVICE"
.export shared_presentation_entry,presentation_entry,presentation_nmi
presentation_entry:
shared_presentation_entry:
    sei
    lda #0
    sta PPUCTRL
    sta PPUMASK
    sta $4015
    jmp boot_initialize
; A pending NMI may cross the switch even though PPUCTRL has been cleared.
; Reveal kind4 and guide kind5 each count refreshes in private scratch.
; Other entry reasons leave scratch untouched. All PPU writes remain in
; the foreground; the established reveal interrupt path keeps its cadence.
presentation_nmi:
    pha
    lda presentation_kind
    cmp #REVEAL_PRESENTATION_KIND
    bne @guide
    inc z:reveal_clock
    pla
    rti
@guide:
    cmp #GUIDE_PRESENTATION_KIND
    bne :+
    inc z:guide_clock
:
    pla
    rti
.include "boot.s"
.include "briefing.s"
.include "shutdown.s"
.include "completion.s"
.include "ending.s"
.include "reveal.s"
.include "guide.s"
.include "generated-assets.inc"
.export reveal_assets_start,reveal_assets_end
reveal_assets_start:
.include "reveal-assets.inc"
reveal_assets_end:
.export presentation_end
presentation_end:
