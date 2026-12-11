; Unlocked automatic card-room airlock at X176, Z64..96, Y0..48.
; Short approach distances preserve the encounter reveal and close views.
DOOR_NORMAL=0
DOOR_TANGENT=2
DOOR_REQUIRES_KEY=0
DOOR_NEAR_LOW=18
DOOR_HOLD_LOW=26
DOOR_NEAR_HIGH=14
DOOR_HOLD_HIGH=22
.define door_open side_door_open
.define door_close_ticks side_door_close_ticks
.define seal_airlock side_door_reset
.define door_update side_door_update
.define door_position_legal side_door_position_legal
.define door_entry_side side_door_entry_side
.define door_passed side_door_passed
.define door_reopen_lock side_door_reopen_lock
.define door_last_distance side_door_last_distance
.define door_card_required side_door_card_required
DOOR_ACTOR_CLEARANCE=8
.include "door_body.inc"
