; Armored core guard uses a longer published warning and recovery interval.
.include "armored.inc"
ATTACK_SECOND=1
ATTACK_RANGED=1
.define attack_reset attack2_reset
.define attack_update attack2_update
.define attack_nmi attack2_nmi
.define attack_in_range attack2_in_range
.define attack_detect_player attack2_detect_player
.define attack_awake attack2_awake
.define attack_state attack2_state
.define attack_age attack2_age
.define attack_token attack2_token
.define attack_seen_token attack2_seen_token
.define attack_seen_state attack2_seen_state
.define attack_outcome attack2_outcome
.define attack_attempts attack2_attempts
.define attack_windup_refreshes attack2_windup_refreshes
.define attack_strike_refreshes attack2_strike_refreshes
.define attack_recovery_refreshes attack2_recovery_refreshes
.define actor_x actor2_x
.define actor_z actor2_z
.define actor_pose actor2_pose
.define figure_visible figure2_visible
.include "attack_body.inc"
