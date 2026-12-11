; Armored core guard uses the shared steering/gait at half normal speed.
.include "armored.inc"
ACTOR_STEP_Q8=ARMORED_STEP_Q8
.export actor2_step_q8=ACTOR_STEP_Q8
.import actor_x,actor_z
.importzp figure_visible
actor_other_x=actor_x
actor_other_visible=figure_visible
ACTOR_SPAWN_X=112
ACTOR_SPAWN_Z=216
ACTOR_ROOM=1
ACTOR_HAS_RACK=0
ACTOR_MIN_X=55
ACTOR_MAX_X=137
ACTOR_MIN_Z=183
ACTOR_MAX_Z=233
.define actor_reset actor2_reset
.define actor_update actor2_update
.define actor_x actor2_x
.define actor_z actor2_z
.define actor_pose actor2_pose
.define actor_mode actor2_mode
.define actor_phase actor2_phase
.define actor_stride actor2_stride
.define actor_tick_count actor2_tick_count
.define actor_moved actor2_moved
.define figure_visible figure2_visible
.include "actor_body.inc"
