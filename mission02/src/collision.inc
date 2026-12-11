; Physical body clearance. Walking limbs fit inside the radius-seven body.
; The strike arm is an animation/reach extension, not a larger solid body.
ACTOR_BODY_RADIUS=7
PLAYER_BODY_RADIUS=4
MELEE_REACH=17
; Extra enemy-to-enemy space keeps aligned wireframe figures easier to read.
; This does not enlarge wall/player colliders or alter melee reach.
ACTOR_PAIR_DISTANCE=20
PLAYER_ACTOR_DISTANCE=ACTOR_BODY_RADIUS+PLAYER_BODY_RADIUS
HALL_LEFT=64
HALL_RIGHT=96
PLAYER_HALL_LEFT=HALL_LEFT+PLAYER_BODY_RADIUS
PLAYER_HALL_RIGHT=HALL_RIGHT-PLAYER_BODY_RADIUS
; Both room chamfers inset by radius on each horizontal axis.
ROOM1_CHAMFER_SUM=288
PLAYER_ROOM1_CHAMFER_SUM=ROOM1_CHAMFER_SUM-2*PLAYER_BODY_RADIUS
ACTOR_ROOM1_CHAMFER_SUM=ROOM1_CHAMFER_SUM-2*ACTOR_BODY_RADIUS
; The new cell is convex: x+z<=368, floor8, ceiling56. Insetting its
; diagonal for an axis-aligned body removes radius from BOTH coordinates.
ROOM2_CHAMFER_SUM=368
PLAYER_CHAMFER_SUM=ROOM2_CHAMFER_SUM-2*PLAYER_BODY_RADIUS
ACTOR_CHAMFER_SUM=ROOM2_CHAMFER_SUM-2*ACTOR_BODY_RADIUS
ROOM2_STEP_Z=176
ROOM2_FLOOR=8
ROOM2_CEILING=56
PLAYER_EYE_ABOVE_FLOOR=32
TARGET_BODY_HEIGHT=40
STEP_APERTURE_BOTTOM=8
STEP_APERTURE_TOP=48
.assert PLAYER_ROOM1_CHAMFER_SUM=280,error,"Storage diagonal clearance must match the generated room"
.assert PLAYER_CHAMFER_SUM=360,error,"Update the player diagonal comparison if its radius changes"
.assert ACTOR_CHAMFER_SUM=354,error,"Actor diagonal clearance must match the generated room"
.assert MELEE_REACH*2 >= PLAYER_ACTOR_DISTANCE*3,error,"Melee must reach a player at legal diagonal contact"

.assert ACTOR_PAIR_DISTANCE >= ACTOR_BODY_RADIUS*2,error,"Peer spacing must contain both physical bodies"
