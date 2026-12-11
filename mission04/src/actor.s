; First instance of the shared actor implementation.
.import actor2_x,actor2_z
.importzp figure2_visible
actor_other_x=actor2_x
actor_other_visible=figure2_visible
; Center the relay guard on the entry corridor, behind both aperture planes.
ACTOR_SPAWN_X=104
ACTOR_SPAWN_Z=80
ACTOR_ROOM=0
ACTOR_HAS_RACK=0
ACTOR_MIN_X=23
ACTOR_MAX_X=121
ACTOR_MIN_Z=23
ACTOR_MAX_Z=121
.include "actor_body.inc"
