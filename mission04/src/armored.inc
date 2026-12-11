; Mission04's core guard reuses the second actor and single projectile slots.
; Times are displayed NTSC refreshes. Motion constants are Q0.8 world units.
.ifndef ARMORED_CONSTANTS_INCLUDED
ARMORED_CONSTANTS_INCLUDED=1
ARMORED_HEALTH=5
ARMORED_STEP_Q8=32
ARMORED_WINDUP_REFRESHES=54
ARMORED_RECOVERY_REFRESHES=60
ARMORED_PROJECTILE_SPEED_Q8=96
ARMORED_PROJECTILE_DAMAGE=2
.assert ARMORED_STEP_Q8>0 .and ARMORED_STEP_Q8<=64,error,"Armored step must fit existing collision substeps"
.assert ARMORED_PROJECTILE_SPEED_Q8=96,error,"Projectile scale is specialized for three-quarter speed"
.assert ARMORED_PROJECTILE_DAMAGE>0 .and ARMORED_PROJECTILE_DAMAGE<3,error,"Armored projectile must be survivable at full integrity"
.endif
