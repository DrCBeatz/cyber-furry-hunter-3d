#!/usr/bin/env python3
"""Generate the Mission04 route, separated guards, repair and landmarks."""
from pathlib import Path
import json
import math
import re
from fractions import Fraction

ROOT = Path(__file__).resolve().parents[1]
ESCAPE_SECONDS = int(re.search(r'^ESCAPE_SECONDS=(\d+)$',
    (ROOT / 'src/encounter.s').read_text(), re.M)[1])
FIGURE_X, FIGURE_Z = 104, 80
FIGURE2_X, FIGURE2_Z = 112, 216
pickup_constants = dict((name,int(value)) for name,value in re.findall(
    r'^(PICKUP_X|PICKUP_Z|PICKUP_RADIUS)=(\d+)$',
    (ROOT/'src/pickup.s').read_text(), re.M))
PICKUP_X, PICKUP_Z, PICKUP_RADIUS = (
    pickup_constants[name] for name in ('PICKUP_X','PICKUP_Z','PICKUP_RADIUS'))
KEYCARD_X, KEYCARD_Z, KEYCARD_RADIUS = 224, 80, 8
collision_constants = dict((name,int(value)) for name,value in re.findall(
    r'^(ACTOR_BODY_RADIUS|PLAYER_BODY_RADIUS|MELEE_REACH|ACTOR_PAIR_DISTANCE)=(\d+)$',
    (ROOT/'src/collision.inc').read_text(), re.M))
ACTOR_RADIUS = collision_constants['ACTOR_BODY_RADIUS']
PLAYER_RADIUS = collision_constants['PLAYER_BODY_RADIUS']
FIGURE_RADIUS = PLAYER_RADIUS + ACTOR_RADIUS
points = [(16,16),(128,16),(128,112),(96,128),(64,128),(16,128),
          (96,176),(64,176)]
# Mission03 keeps its entry room open; no rack geometry or occluder is emitted.
# Storage's far-right corner is a convex chamfer, X+Z<=240.
storage_corner = len(points)
points.append((112,128))
vertices, vertex_points, heights, offsets, edges, face_masks = [], [], [], [], [], []

def vertex(point, height):
    value = (points[point][0], height, points[point][1])
    if value not in vertices:
        vertices.append(value)
        vertex_points.append(point)
        heights.append(height)
        offsets.append(0)
    return vertices.index(value)

def edge(a, ah, b, bh, faces=0):
    edges.append((vertex(a,ah),vertex(b,bh)))
    face_masks.append(faces)

for a,b in ((0,1),(2,storage_corner),(storage_corner,3),(4,5),(5,0)):
    edge(a,0,b,0)
for a,b in ((0,1),(1,2),(2,storage_corner),(storage_corner,3),(3,4),(4,5),(5,0)):
    edge(a,64,b,64)
for p in (*range(6),storage_corner):
    edge(p,0,p,64)
edge(3,48,4,48)
for a,b in ((3,6),(7,4)):
    edge(a,0,b,0)
    edge(a,48,b,48)
for p in (6,7):
    edge(p,0,p,48)

# East branch: an X-facing opening in the entry room joins a short corridor
# to an independent rectangular card room. A separate automatic door
# closes its far opening without changing the corridor or room ceiling.
side_point_start = len(points)
points += [(128,64),(128,96),(176,64),(176,96),
           (176,48),(240,48),(240,112),(176,112)]
sa,sb,sc,sd,se,sf,sg,sh=range(side_point_start,side_point_start+8)
side_vertex_start,side_edge_start=len(vertices),len(edges)
edge(1,0,sa,0)
edge(sb,0,2,0)
for q in (sa,sb): edge(q,0,q,48)
edge(sa,48,sb,48)
for a,b in ((sa,sc),(sb,sd)):
    edge(a,0,b,0)
    edge(a,48,b,48)
for q in (sc,sd): edge(q,0,q,48)
edge(sc,0,sd,0)
edge(sc,48,sd,48)
for a,b in ((se,sf),(sf,sg),(sg,sh),(sh,sd),(sc,se)):
    edge(a,0,b,0)
    edge(a,48,b,48)
for q in (se,sf,sg,sh): edge(q,0,q,48)
side_point_end,side_vertex_end,side_edge_end=len(points),len(vertices),len(edges)

# The entry panel has a center seam and an upward chevron. All three strokes
# belong to the closed-door ranges and disappear together when it opens.
side_door_point,side_door_vertex_start,side_door_edge_start=len(points),len(vertices),len(edges)
points += [(176,80),(176,72),(176,88)]
edge(side_door_point,0,side_door_point,48)
side_door_chevron_edge_start=len(edges)
edge(side_door_point+1,22,side_door_point,30)
edge(side_door_point,30,side_door_point+2,22)
side_door_chevron_edge_end=len(edges)
side_door_point_end,side_door_vertex_end,side_door_edge_end=len(points),len(vertices),len(edges)
side_door_chevron_segments=[[[176,22,72],[176,30,80]],[[176,30,80],[176,22,88]]]

# One shallow step into room2. The doorway opens above its eight-unit riser;
# the hall ceiling stays48 while room2's ceiling rises to56 for equal headroom.
# These boundaries remain visible with the door open.
edge(7,0,6,0)
edge(7,8,6,8)
edge(7,48,6,48)
edge(7,56,6,56)
for p in (6,7):
    edge(p,48,p,56)

# The core door is automatic. One center seam keeps it visibly closed;
# the threshold, lintel and jambs remain structural when the panel opens.
door_point, door_vertex_start, door_edge_start = len(points),len(vertices),len(edges)
points.append((80,176))
door_seam_segments=[[[80,8,176],[80,48,176]]]
edge(door_point,8,door_point,48)
door_point_end,door_vertex_end,door_edge_end=len(points),len(vertices),len(edges)
# Empty legacy ranges keep generic diagnostics compatible without lock art.
lock_point_start=lock_point_end=len(points)
lock_vertex_start=lock_vertex_end=len(vertices)
lock_edge_start=lock_edge_end=len(edges)
lock_segments=[]

# Convex five-sided second room. The far-right corner is clipped by x+z<=368:
# the diagonal joins (144,224) to (128,240), replacing the old square corner.
room2_point_start, room2_vertex_start, room2_edge_start = len(points), len(vertices), len(edges)
points += [(48,176),(144,176),(144,224),(128,240),(48,240)]
p0,p1,p2,p3,p4=range(room2_point_start,room2_point_start+5)
for a,b in ((p0,7),(6,p1),(p1,p2),(p2,p3),(p3,p4),(p4,p0)):
    edge(a,8,b,8)
    edge(a,56,b,56)
for p in (p0,p1,p2,p3,p4):
    edge(p,8,p,56)
room2_point_end, room2_vertex_end, room2_edge_end = len(points), len(vertices), len(edges)

# The core terminal starts as a double diamond on its far wall.
# Shutdown removes the inner four edges; no extra geometry is introduced.
# It occupies the old exit range, outside all conditional item ranges.
exit_point_start, exit_vertex_start, exit_edge_start = len(points), len(vertices), len(edges)
points += [(80,239),(96,239),(112,239),(89,239),(103,239)]
for a,ah,b,bh in ((0,30,1,46),(1,46,2,30),(2,30,1,14),(1,14,0,30),
                  (3,30,1,37),(1,37,4,30),(4,30,1,23),(1,23,3,30)):
    edge(exit_point_start+a,ah,exit_point_start+b,bh)
exit_point_end, exit_vertex_end, exit_edge_end = len(points), len(vertices), len(edges)

# Four strokes form E for extraction, on the east wall of the entry bay.
# This is fixed world geometry, so it rotates/perspective-clips with the room.
extraction_point_start, extraction_vertex_start, extraction_edge_start=len(points),len(vertices),len(edges)
points += [(239,88),(239,72)]
for a,ah,b,bh in ((0,14,0,38),(0,38,1,38),(0,26,1,26),(0,14,1,14)):
    edge(extraction_point_start+a,ah,extraction_point_start+b,bh)
extraction_point_end,extraction_vertex_end,extraction_edge_end=len(points),len(vertices),len(edges)

# No rack or collectible objectives in this walkable-only comparison.
# Empty item ranges preserve the established renderer dispatch ABI.
obstacle_start = len(edges)
obstacle_vertex_start = obstacle_vertex_end = len(vertices)
module_point_start=module_point_end=len(points)
module_edge_start=module_edge_end=len(edges)
module_vertex_start=module_vertex_end=len(vertices)
keycard_point_start=keycard_point_end=len(points)
keycard_edge_start=keycard_edge_end=len(edges)
keycard_vertex_start=keycard_vertex_end=len(vertices)

figure_point = len(points)
figure_vertex_start = len(vertices)
figure_edge_start = len(edges)
points.append((FIGURE_X,FIGURE_Z))
# The armored sentinel holds a wide plated torso between its broad head and
# planted legs. Hands and feet keep the established body joint indices, so
# the distance-driven gait and attack poses use the same runtime path.
armored_local = [(-3,40),(-3,32),(3,32),(3,40),(0,18),(0,33),
                 (-6,31),(-7,23),(6,31),(7,28),(-4,9),(-5,0),(4,9),(5,0)]
armored_walk_a = armored_local[:6] + [(-6,31),(-7,24),(6,31),(7,29),
                                     (-4,9),(-5,0),(6,11),(4,3)]
armored_walk_b = armored_local[:6] + [(-6,31),(-7,22),(6,31),(7,27),
                                     (-6,11),(-4,3),(4,9),(5,0)]
# Raise both forearms around the head for the long charge warning, then
# extend the firing arm. The chest plate stays rigid through every live pose.
armored_windup = armored_local[:6] + [(-6,31),(-1,40),(6,31),(1,42)] + armored_local[10:]
armored_strike = armored_local[:6] + [(-6,31),(2,28),(6,31),(18,20)] + armored_local[10:]
armored_death = [(-14,7),(-14,2),(-8,2),(-8,7),(2,2),(-11,2),
                 (-6,5),(0,0),(3,5),(1,4),(8,1),(16,0),(7,5),(13,2)]
armored_poses = [armored_local, armored_walk_a, armored_walk_b,
                 armored_windup, armored_strike, armored_death]
armored_edges = [(0,1),(1,2),(2,3),(3,0),(5,4),
                 (6,7),(8,9),(4,10),(10,11),(4,12),(12,13)]

# The ranged figure has a square head and a supported, outward-pointing arm.
# Joint5 meets the midpoint of the head's lower edge and supplies the spine
# and shoulder junction, using the same fourteen joints and thirteen lines.
standard_local = [(-3,40),(-3,32),(3,32),(3,40),(0,18),(0,32),
         (-6,26),(2,28),(2,28),(7,28),(-3,9),(-4,0),(3,9),(4,0)]
# Both silhouettes retain the distance-driven support/swing-foot sequence.
# The ranged figure keeps its arms together while stepping.
standard_walk_a = standard_local[:6] + [(-6,27),(2,29),(2,29),(7,29),
                     (-3,9),(-4,0),(5,11),(3,3)]
standard_walk_b = standard_local[:6] + [(-6,25),(2,27),(2,27),(7,27),
                     (-5,11),(-3,3),(3,9),(4,0)]
standard_windup = standard_local[:6] + [(-6,29),(3,34),(5,34),(6,42)] + standard_local[10:]
# The relay floor is zero, so the firing muzzle meets the shared bolt at height28.
standard_strike = standard_local[:6] + [(-6,28),(5,28),(5,28),(18,28)] + standard_local[10:]
standard_death = [(-14,7),(-14,2),(-8,2),(-8,7),(2,2),(-11,2),
         (-7,0),(0,0),(-5,5),(1,4),(8,1),(16,0),(7,5),(13,2)]
standard_poses = [standard_local, standard_walk_a, standard_walk_b, standard_windup, standard_strike, standard_death]
standard_edges = [(0,1),(1,2),(2,3),(3,0),(5,4),
                (5,6),(6,7),(5,8),(8,9),(4,10),(10,11),(4,12),(12,13)]

# Append extra head joints so torso, hands, knees and feet retain their indices.
# The outer contour carries the species at small projected sizes.
# Short squared ears, a broad brow and a flat jaw distinguish the bear-like
# helmet from the existing fox's pointed muzzle. The chin meets joint5.
bear_head = [(-7,33),(-7,42),(-3,39),(3,39),(7,42),(7,33)]
fox_head = [(-5,36),(-5,42),(0,38),(5,42),(5,36),(0,32)]
bear_head_indices = [0,1,2,3,14,15]
fox_head_indices = [0,1,2,3,14,15]

def animal_poses(body_poses, head, death_anchor, death_height=2):
    result = []
    for index, body in enumerate(body_poses):
        contour = head
        if index == 5:
            # Lay the same outline sideways at floor level for the death pose.
            contour = [(death_anchor-round((height-32)/2), death_height+round(offset/2))
                       for offset,height in head]
        result.append(contour[:4] + body[4:] + contour[4:])
    return result

armored_poses = animal_poses(armored_poses, bear_head, -11, death_height=4)
# The shoulders also form the breastplate's upper corners. Only its two
# lower corners need additional vertices. Its death outline lies on the floor.
armor_vertices = [(-4,18),(4,18)]
armor_death_vertices = [(-5,1),(7,1)]
for index, pose in enumerate(armored_poses):
    pose.extend(armor_death_vertices if index == 5 else armor_vertices)
armor_indices = [6,8,17,16]
standard_poses = animal_poses(standard_poses, fox_head, -11)
armored_local = armored_poses[0]
standard_local = standard_poses[0]
bear_contour = [0,1,2,3,14,15]
fox_contour = [0,1,2,3,14,15]
armored_edges = list(zip(bear_contour, bear_contour[1:]+bear_contour[:1])) + armored_edges[4:]
armored_edges += list(zip(armor_indices, armor_indices[1:] + armor_indices[:1]))
standard_edges = list(zip(fox_contour, fox_contour[1:]+fox_contour[:1])) + standard_edges[4:]
# Encounter slot0 belongs to storage and slot1 to the raised control room.
first_poses, first_edges = standard_poses, standard_edges
second_poses, second_edges = armored_poses, armored_edges
first_local, second_local = first_poses[0], second_poses[0]
pose_names = ('neutral','walkA','walkB','attackWindup','attackStrike','death')
death_constants = dict((name,int(value)) for name,value in re.findall(
    r'^(ENEMY_DEATH_POSE|ENEMY_DEATH_REFRESHES)=(\d+)$',
    (ROOT/'src/death.inc').read_text(), re.M))
assert pose_names[death_constants['ENEMY_DEATH_POSE']] == 'death'
foot_joints = dict(left=11,right=13)
for actor_poses in (first_poses, second_poses):
    neutral = actor_poses[0]
    assert all(len(pose) == len(neutral) for pose in actor_poses)
    assert all(pose[:6] == neutral[:6] for pose in actor_poses[:5])
    assert all(min(pose[j][1] for j in foot_joints.values()) == 0 for pose in actor_poses)
    assert [pose[11][1] for pose in actor_poses[:3]] == [0,0,3]
    assert [pose[13][1] for pose in actor_poses[:3]] == [0,3,0]
    assert all(pose[10:14] == neutral[10:14] for pose in actor_poses[3:5])
    for index, pose in enumerate(actor_poses):
        # These bounds are certificates used by the assembly visibility paths.
        assert all(abs(offset) <= (18 if index >= 4 else 7) for offset,height in pose)
        maximum_height = 8 if index == 5 else max(height for offset,height in actor_poses[0])
        assert all(0 <= height <= maximum_height for offset,height in pose)
for offset,height in first_local:
    # World vertices hold the shared root; first_local offset is camera-facing.
    vertices.append((FIGURE_X,height,FIGURE_Z))
    vertex_points.append(figure_point)
    heights.append(height)
    offsets.append(offset)
for a,b in first_edges:
    edges.append((figure_vertex_start+a,figure_vertex_start+b))
    face_masks.append(0)

# The medical marker is a real world-space cross: a vertical stem and two
# perpendicular horizontal arms. It keeps a recognizable plus silhouette from
# every horizontal direction using only three lines. Its lowest vertex is on
# the floor; no billboard scaling, floating bob or animated rotation is used.
figure_vertex_end, figure_edge_end = len(vertices), len(edges)
pickup_point_start, pickup_vertex_start, pickup_edge_start = len(points), len(vertices), len(edges)
points += [(PICKUP_X,PICKUP_Z),(PICKUP_X-6,PICKUP_Z),(PICKUP_X+6,PICKUP_Z),
           (PICKUP_X,PICKUP_Z-6),(PICKUP_X,PICKUP_Z+6)]
edge(pickup_point_start,0,pickup_point_start,16)
edge(pickup_point_start+1,8,pickup_point_start+2,8)
edge(pickup_point_start+3,8,pickup_point_start+4,8)

pickup_point_end, pickup_vertex_end, pickup_edge_end = len(points), len(vertices), len(edges)
figure2_point, figure2_vertex_start, figure2_edge_start = len(points), len(vertices), len(edges)
points.append((FIGURE2_X,FIGURE2_Z))
for offset,height in second_local:
    vertices.append((FIGURE2_X,height+8,FIGURE2_Z))
    vertex_points.append(figure2_point)
    heights.append(height+8)
    offsets.append(offset)
for a,b in second_edges:
    edges.append((figure2_vertex_start+a,figure2_vertex_start+b))
    face_masks.append(0)
figure2_vertex_end, figure2_edge_end = len(vertices), len(edges)

# A moving camera-facing diamond uses the shared world visibility path.
projectile_point, projectile_vertex_start, projectile_edge_start = len(points), len(vertices), len(edges)
points.append((FIGURE2_X,FIGURE2_Z))
for offset,height in ((0,30),(2,28),(0,26),(-2,28)):
    vertices.append((FIGURE2_X,height,FIGURE2_Z))
    vertex_points.append(projectile_point)
    heights.append(height)
    offsets.append(offset)
for a,b in ((0,1),(1,2),(2,3),(3,0)):
    edges.append((projectile_vertex_start+a,projectile_vertex_start+b))
    face_masks.append(0)
projectile_vertex_end,projectile_edge_end=len(vertices),len(edges)

scene = dict(
    name='Mission 04 ranged entry and armored core sentinel',
    points=points, vertices=vertices, vertexPoints=vertex_points, heights=heights,
    vertexOffsets=offsets, edges=edges, boxEdgeFaceMasks=face_masks,
    obstacleEdgeStart=obstacle_start, obstacleEdgeEnd=module_edge_start,
    obstacleVertexStart=obstacle_vertex_start, obstacleVertexEnd=obstacle_vertex_end,
    boxFaceBits=dict(negativeX=1,positiveX=2,bottom=4,top=8,negativeZ=16,positiveZ=32),
    figure=dict(x=FIGURE_X,z=FIGURE_Z,pointIndex=figure_point,vertexStart=figure_vertex_start,
                edgeStart=figure_edge_start,edgeEnd=figure_edge_end,vertexEnd=figure_vertex_end,localVertices=first_local,edges=first_edges,
                poses=[dict(index=i,name=name,localVertices=pose,
                            footHeights={side:pose[j][1] for side,j in foot_joints.items()},
                            groundedFeet=[side for side,j in foot_joints.items() if pose[j][1] == 0])
                       for i,(name,pose) in enumerate(zip(pose_names,first_poses))],
                footJoints=foot_joints,
                gaitSequence=['walkA','neutral','walkB','neutral'],
                attackPoses=dict(windup=3,strike=4),
                maximumPoseHeight=max(height for pose in first_poses for offset,height in pose),
                footLiftHeight=3,worldFootLocking=False,
                runtimePosition=True,positionFractionBits=8,
                rendererPositionFractionBits=4,rendererPositionRounding='nearest, ties upward',
                collisionRadius=FIGURE_RADIUS,bodyRadius=ACTOR_RADIUS,
                cameraFacing=True,height=42,collisionInset=[FIGURE_X-FIGURE_RADIUS,FIGURE_Z-FIGURE_RADIUS,FIGURE_X+FIGURE_RADIUS,FIGURE_Z+FIGURE_RADIUS],
                collisionEscapeIfInitiallyInside=True),
    healthItem=dict(x=PICKUP_X,z=PICKUP_Z,radius=PICKUP_RADIUS,
                    pointStart=pickup_point_start,pointEnd=pickup_point_end,
                    vertexStart=pickup_vertex_start,vertexEnd=pickup_vertex_end,
                    edgeStart=pickup_edge_start,edgeEnd=pickup_edge_end,
                    height=16,armHalfWidth=6,armHeight=8,grounded=True,
                    cameraFacing=False,spin=False,shape='three-axis medical cross'),
    module=dict(enabled=False,name='No collectible in layout prototype',position=[112,8,216],
                shape='square package with central die and corner traces',
                bounds=dict(x=[104,120],y=[8,24],z=216),
                pointStart=module_point_start,pointEnd=module_point_end,
                topEdge=module_edge_start+1,topHeight=24,bottomEdge=module_edge_start+3,
                vertexStart=module_vertex_start,vertexEnd=module_vertex_end,
                edgeStart=module_edge_start,edgeEnd=module_edge_end,
                collectRegion=[102,206,122,226],requiresLivingPlayer=True,
                requiredForShutdown=True,heals=False,blocksMovement=False,
                floorHeight=8,sharedRackEdge=False,worldClippedDetails=True),
    keycard=dict(enabled=False,name='No keycard in layout prototype',position=[KEYCARD_X,0,KEYCARD_Z],
                shape='upright card with clipped upper-right corner',
                bounds=dict(x=KEYCARD_X,y=[0,14],z=[75,85]),
                pointStart=keycard_point_start,pointEnd=keycard_point_end,
                vertexStart=keycard_vertex_start,vertexEnd=keycard_vertex_end,
                edgeStart=keycard_edge_start,edgeEnd=keycard_edge_end,
                collectRegion=[KEYCARD_X-KEYCARD_RADIUS,KEYCARD_Z-KEYCARD_RADIUS,
                               KEYCARD_X+KEYCARD_RADIUS,KEYCARD_Z+KEYCARD_RADIUS],
                stateVariable='keycard_count',floorHeight=0,
                requiredForShutdown=False,unlocksDoor=True,blocksMovement=False,
                cameraFacing=False,spin=False,facing='west; fixed X / YZ plane',worldClippedDetails=True),
    exit=dict(region=[80,216,112,236],requiresBothEnemiesDefeated=True,
              requiresModule=False,input='Fresh A without left/right strafing while inside core activation region',
              automaticallyCompletes=False,markerPlaneZ=239,
              pointStart=exit_point_start,pointEnd=exit_point_end,
              vertexStart=exit_vertex_start,vertexEnd=exit_vertex_end,
              edgeStart=exit_edge_start,edgeEnd=exit_edge_end,
              shape='eight-line double diamond; inner four edges turn off after activation',
              shutdownVariable='escape_active',innerEdgeStart=exit_edge_start+4,blocksMovement=False),
    eyeHeight=32, roomFloorHeights=[0,0,8,0,0], roomEyeHeights=[32,32,40,32,32], stepPlaneZ=176, stepHeight=8, focalLength=64, viewport=[128,128], nearPlane=4,
    cameraFractionBits=4, screenFractionBits=3, trigFractionBits=12,
    start=dict(x=216,z=80,yaw=192),
    collision=dict(radius=PLAYER_RADIUS,actorBodyRadius=ACTOR_RADIUS,
                   actorPairDistance=collision_constants['ACTOR_PAIR_DISTANCE'],playerActorDistance=FIGURE_RADIUS,
                   meleeReach=collision_constants['MELEE_REACH'],
                   actorLegalInset=dict(main=[16+ACTOR_RADIUS,16+ACTOR_RADIUS,128-ACTOR_RADIUS,128-ACTOR_RADIUS]),
                   main=[16,16,128,128],passage=[64,128,96,176],room2=[48,176,144,240],
                   mainPlayerSumMaximum=232,mainActorSumMaximum=226,
                   passagePolygon=[[64,128],[96,128],[96,176],[64,176]],
                   obstacle=None,
                   legalInset=dict(main=[20,20,124,124],passage=[68,124,92,180],
                                   room2=[52,180,140,236])),
    scope='Defeat both guards, activate core shutdown, then return to extraction before the countdown expires.')
scene['figure2'] = dict(scene['figure'], x=FIGURE2_X,z=FIGURE2_Z,
    pointIndex=figure2_point,vertexStart=figure2_vertex_start,vertexEnd=figure2_vertex_end,
    edgeStart=figure2_edge_start,edgeEnd=figure2_edge_end,
    collisionInset=[FIGURE2_X-FIGURE_RADIUS,FIGURE2_Z-FIGURE_RADIUS,FIGURE2_X+FIGURE_RADIUS,FIGURE2_Z+FIGURE_RADIUS])
for key, role, species, actor_poses, actor_edges, head_indices in (
    ('figure', 'ranged', 'fox', first_poses, first_edges, fox_head_indices),
    ('figure2', 'armored ranged', 'bear', second_poses, second_edges, bear_head_indices),
):
    scene[key].update(role=role, species=species, localVertices=actor_poses[0], edges=actor_edges,
        headJointIndices=head_indices, headEdgeCount=len(head_indices),
        bodyJointIndices=list(range(4,14)), height=max(height for offset,height in actor_poses[0]),
        maximumPoseHeight=max(height for pose in actor_poses for offset,height in pose),
        deathPose=death_constants['ENEMY_DEATH_POSE'],
        deathDisplayedRefreshes=death_constants['ENEMY_DEATH_REFRESHES'],
        poses=[dict(index=i,name=name,localVertices=pose,
                    footHeights={side:pose[j][1] for side,j in foot_joints.items()},
                    groundedFeet=[side for side,j in foot_joints.items() if pose[j][1] == 0])
               for i,(name,pose) in enumerate(zip(pose_names,actor_poses))])
scene['figure2']['armorJointIndices'] = armor_indices
scene['figure2']['armorEdgeCount'] = len(armor_indices)
scene['figure2']['silhouette'] = 'Broad bear-like helmet and rigid trapezoid breastplate'
scene['projectile'] = dict(pointIndex=projectile_point, vertexStart=projectile_vertex_start,
    vertexEnd=projectile_vertex_end, edgeStart=projectile_edge_start, edgeEnd=projectile_edge_end,
    height=28, visualRadius=2, collisionRadius=1, cameraFacing=True, maximumActive=1,
    impact=dict(state=2,radius=3,localVertices=[[-3,31],[3,31],[3,25],[-3,25]],
                edges=[[0,2],[1,3]],minimumDisplayedRefreshes=18))
# Five convex cells share a four-aperture tree. The two Z openings use
# X64..96; the two X openings use Z64..96. Original rooms retain chamfers.
portal_cells = [([16,0,16],[128,64,128]),([64,0,128],[96,48,176]),([48,8,176],[144,56,240]),([128,0,64],[176,48,96]),([176,0,48],[240,48,112])]
cell_sum_maximum = {0:240, 2:368}

def cell_contains(cell, point):
    lo,hi=portal_cells[cell]
    return all(lo[axis] <= point[axis] <= hi[axis] for axis in range(3)) and (
        cell not in cell_sum_maximum or point[0]+point[2]<=cell_sum_maximum[cell])

def cell_intersects_edge(cell, a, b):
    # Ownership for coarse rejection is ANY intersecting portion, unlike the
    # whole-edge certificate used to bypass exact clipping. In particular a
    # hall jamb at y0..48 is still partly visible from the raised y8 room.
    lo,hi=portal_cells[cell]
    da=[v for axis in range(3) for v in (a[axis]-lo[axis],hi[axis]-a[axis])]
    db=[v for axis in range(3) for v in (b[axis]-lo[axis],hi[axis]-b[axis])]
    if cell in cell_sum_maximum:
        da.append(cell_sum_maximum[cell]-a[0]-a[2])
        db.append(cell_sum_maximum[cell]-b[0]-b[2])
    enter,leave=Fraction(0),Fraction(1)
    for p,q in zip(da,db):
        if p<0 and q<0:return False
        if p<0:enter=max(enter,Fraction(-p,q-p))
        elif q<0:leave=min(leave,Fraction(-p,q-p))
        if enter>leave:return False
    return True
UPPER_CORRIDOR_MASK = 128
portal_masks = []
for i,(a,b) in enumerate(edges):
    dynamic = figure_edge_start <= i < figure_edge_end or figure2_edge_start <= i < figure2_edge_end or i >= projectile_edge_start
    mask = 0
    if not dynamic:
        for bit,(lo,hi) in enumerate(portal_cells):
            if all(cell_contains(bit,vertices[v]) for v in (a,b)):
                mask |= 1 << bit
        # From the raised room, an aligned eye and both endpoints stay within
        # the open aperture's X/Y slabs. Their entire sightline is visible.
        if mask & 2 and min(vertices[a][1], vertices[b][1]) >= 8:
            mask |= UPPER_CORRIDOR_MASK
    portal_masks.append(mask)
# Static vertex containment is invariant under camera movement. Dynamic
# billboard vertices retain runtime outcodes, even at their initial roots.
# Bits match portal_bound_axis: Zmin,Zmax,Xmin,Xmax,Ymin,Ymax.
# Bit64 marks X+Z beyond the storage/control-room chamfer respectively.
static_cell_codes = [[] for _ in portal_cells]
for index, point in enumerate(vertices):
    dynamic = (figure_vertex_start <= index < figure_vertex_end or
               figure2_vertex_start <= index < figure2_vertex_end or index >= projectile_vertex_start)
    if not dynamic:
        assert offsets[index] == 0, 'Static cell metadata requires a fixed world vertex'
    for cell, (lo, hi) in enumerate(portal_cells):
        code = 0
        for order, axis in enumerate((2, 0, 1)):
            if point[axis] < lo[axis]: code |= 1 << (2*order)
            if point[axis] > hi[axis]: code |= 1 << (2*order+1)
        if cell in cell_sum_maximum and point[0]+point[2]>cell_sum_maximum[cell]: code |= 64
        static_cell_codes[cell].append(255 if dynamic else code)
scene['portal'] = dict(cells=[dict(min=lo,max=hi,horizontalCoordinate='x')
                            for cell,(lo,hi) in enumerate(portal_cells)],
    aperture=dict(x=[64,96],y=[0,48],z=128),staticEdgeCellMasks=portal_masks,
    corridorWallsOpaque=True,boxOpacitySeparate=False,
    staticVertexRoomCodes=static_cell_codes[0],staticVertexCorridorCodes=static_cell_codes[1],staticVertexRoom2Codes=static_cell_codes[2],staticVertexSidehallCodes=static_cell_codes[3],staticVertexCardroomCodes=static_cell_codes[4],
    apertures=[dict(x=[64,96],y=[0,48],z=128,cells=[0,1]),dict(x=[64,96],y=[8,48],z=176,cells=[1,2]),dict(x=128,y=[0,48],z=[64,96],cells=[0,3]),dict(x=176,y=[0,48],z=[64,96],cells=[3,4])],
    corridorHorizontalCoordinate="x",corridorHorizontalBounds=[64,96],
    room0HalfPlane=dict(normal=[1,0,1],maximum=240),
    room2HalfPlane=dict(normal=[1,0,1],maximum=368))
scene['portal']['upperCorridorMask'] = UPPER_CORRIDOR_MASK
scene['portal']['upperCorridorEdges'] = [
    index for index, mask in enumerate(portal_masks)
    if mask & UPPER_CORRIDOR_MASK
]
scene['scope'] = 'Mission 04 escape test: clear relay ranged and raised-core armored sentinel, activate shutdown with A at core, return through automatic doors to extraction before time expires.'
# Each edge belongs to a finite cell. Billboard limbs may extend across a
# doorway, so their render owner is their root room plus adjacent halls.
# Room rejection only skips a whole owner when its doorway cone cannot touch
# the view; per-edge portal clipping still handles all retained limbs.
edge_rooms=[sum(1<<cell for cell in range(5) if cell_intersects_edge(cell,vertices[a],vertices[b]))
            for a,b in edges]
for e in range(figure_edge_start,figure_edge_end): edge_rooms[e]=11
for e in range(figure2_edge_start,figure2_edge_end): edge_rooms[e]=6
for e in range(projectile_edge_start,projectile_edge_end): edge_rooms[e]=31
vertex_rooms=[0]*len(vertices)
for e,(a,b) in enumerate(edges):
    vertex_rooms[a] |= edge_rooms[e]
    vertex_rooms[b] |= edge_rooms[e]
point_rooms=[0]*len(points)
for v,point in enumerate(vertex_points): point_rooms[point] |= vertex_rooms[v]
assert all(edge_rooms) and all(vertex_rooms) and all(point_rooms)
scene['door']=dict(planeZ=176,x=[64,96],y=[8,48],initiallyOpen=False,
    stateVariable='door_open',states=['closed','open'],requiresKeycard=False,automatic=True,opaqueWhenClosed=True,
    pointIndex=door_point,pointEnd=door_point_end,vertexStart=door_vertex_start,vertexEnd=door_vertex_end,
    edgeStart=door_edge_start,edgeEnd=door_edge_end,
    seamSegments=door_seam_segments,
    appearance='structural riser/lintel and jambs with a single closed-only center seam',
    padlock=dict(enabled=False,planeZ=176,bounds=dict(min=[74,24,176],max=[86,39,176]),
        pointStart=lock_point_start,pointEnd=lock_point_end,
        vertexStart=lock_vertex_start,vertexEnd=lock_vertex_end,
        edgeStart=lock_edge_start,edgeEnd=lock_edge_end,segments=lock_segments,
        bodyStrokeCount=0,shackleStrokeCount=0,hardwareSprites=0,
        visibleWhile='door_open == 0',perspective='ordinary fixed world-space lines'))
scene['sideDoor']=dict(planeX=176,z=[64,96],y=[0,48],initiallyOpen=False,
    stateVariable='side_door_open',states=['closed','open'],requiresKeycard=False,
    opaqueWhenClosed=True,automatic=True,
    pointIndex=side_door_point,pointEnd=side_door_point_end,vertexStart=side_door_vertex_start,vertexEnd=side_door_vertex_end,
    edgeStart=side_door_edge_start,edgeEnd=side_door_edge_end,
    appearance='structural threshold, lintel and jambs with closed-only center seam and upward chevron',
    chevron=dict(segments=side_door_chevron_segments,edgeStart=side_door_chevron_edge_start,
                 edgeEnd=side_door_chevron_edge_end,visibleWhile='side_door_open == 0'))
scene['entryCeilingRestoredEdge']=[[128,64,16],[128,64,112]]
scene['rackRemoved']=True
scene['extraction']=dict(position=[239,26,80],shape='four-line E on entry east wall',
    pointStart=extraction_point_start,pointEnd=extraction_point_end,
    vertexStart=extraction_vertex_start,vertexEnd=extraction_vertex_end,
    edgeStart=extraction_edge_start,edgeEnd=extraction_edge_end,
    active=True,requiresCoreShutdown=True,collectRegion=[208,64,236,96],
    input='Automatic extraction while countdown remains above zero',blocksMovement=False)
scene['prototype']=dict(mission=4,walkableOnly=False,encounterTest=True,cellRoute=[4,3,0,1,2],
    roomNames={'4':'Entry / extraction','0':'Relay chamber','2':'Core chamber'},
    liveEnemies=2,collectibles=1,coreActivation=True,escapeCountdown=True,
    escapeDurationSeconds=ESCAPE_SECONDS,clock='One second per60 unpaused NTSC NMI refreshes')
for name in ('figure','figure2','healthItem','projectile'):scene[name]['enabled']=True
scene['room1']=dict(polygon=[[16,16],[128,16],[128,112],[112,128],[16,128]],
    min=[16,0,16],max=[128,64,128],halfPlane=dict(normal=[1,1],maximum=240),
    floorHeight=0,ceilingHeight=64)
scene['room2']=dict(pointStart=room2_point_start,pointEnd=room2_point_end,
    vertexStart=room2_vertex_start,vertexEnd=room2_vertex_end,
    edgeStart=room2_edge_start,edgeEnd=room2_edge_end,min=[48,8,176],max=[144,56,240],
    polygon=[[48,176],[144,176],[144,224],[128,240],[48,240]],halfPlane=dict(normal=[1,1],maximum=368),floorHeight=8,ceilingHeight=56)
scene['collision']['actorLegalInset']['room2']=[55,183,137,233]
scene['collision']['room2PlayerSumMaximum']=360
scene['collision']['room2ActorSumMaximum']=354
scene['figure2']['floorHeight']=8
scene['figure2']['room']=2
scene['figure']['floorHeight']=0
scene['figure']['room']=0
scene['collision']['sidePassage']=[128,64,176,96]
scene['collision']['cardroom']=[176,48,240,112]
scene['collision']['legalInset']['sidePassage']=[124,68,180,92]
scene['collision']['legalInset']['cardroom']=[180,52,236,108]
scene['sidePassage']=dict(min=[128,0,64],max=[176,48,96],polygon=[[128,64],[176,64],[176,96],[128,96]],floorHeight=0,ceilingHeight=48)
scene['cardroom']=dict(min=[176,0,48],max=[240,48,112],polygon=[[176,48],[240,48],[240,112],[176,112]],floorHeight=0,ceilingHeight=48)
scene['healthItem']['floorHeight']=0
scene['healthItem']['room']=0
# Keep disabled legacy descriptors honest for tools; these ranges are empty.
scene['module'].update(shape='none',position=None,bounds=None,collectRegion=None,
    requiredForShutdown=False,topEdge=None,bottomEdge=None,topHeight=None)
scene['keycard'].update(shape='none',position=None,bounds=None,collectRegion=None,
    unlocksDoor=False,requiredForShutdown=False)
scene['door']['padlock'].update(bounds=None,segments=[],visibleWhile='never')
scene['visibility']=dict(pointRooms=point_rooms,vertexRooms=vertex_rooms,edgeRooms=edge_rooms,
    cameraCells=5,preTransformRoomRejection=True,debugOverride='scene_cull_disabled')
(ROOT/'assets/scene.json').write_text(json.dumps(scene,indent=2)+'\n')

# Reproducible top-down review diagram; game geometry remains the source.
def map_point(point):
    return f"{point[0]+16},{280-point[1]}"
polygons=[scene['room1']['polygon'],scene['collision']['passagePolygon'],
          scene['room2']['polygon'],scene['sidePassage']['polygon'],scene['cardroom']['polygon']]
map_svg=['<svg xmlns="http://www.w3.org/2000/svg" width="900" height="870" viewBox="0 0 300 290">',
    '<rect width="300" height="290" fill="#10151d"/>',
    '<style>text{font-family:monospace;fill:#e7edf7} .small{font-size:5px}.label{font-size:6px;font-weight:bold}</style>',
    '<text x="16" y="15" font-size="9">MISSION 04 / TWO ENCOUNTERS</text>']
for index,polygon in enumerate(polygons):
    fill='#293346' if index!=2 else '#354558'
    map_svg.append(f'<polygon points="{" ".join(map_point(p) for p in polygon)}" fill="{fill}" stroke="#e7edf7" stroke-width="0.7"/>')
map_svg += [
    '<path d="M144 184V216 M80 152H112" stroke="#293346" stroke-width="1.2"/>',
    '<path d="M192 184V216 M80 104H112" stroke="#ffb85c" stroke-width="2"/>',
    '<path d="M80 102H112 M80 106H112" stroke="#8acfff" stroke-width="0.7"/>',
    '<path d="M232 200H96V65H112" fill="none" stroke="#74caca" stroke-width="1" stroke-dasharray="3 3"/>',
    '<circle cx="232" cy="200" r="2.5" fill="#74caca"/>',
    '<text x="228" y="178" class="label" text-anchor="middle">ENTRY /</text>',
    '<text x="228" y="186" class="label" text-anchor="middle">EXTRACTION</text>',
    '<text x="78" y="228" class="label" text-anchor="middle">RELAY CHAMBER</text>',
    '<text x="112" y="84" class="label" text-anchor="middle">CORE CHAMBER</text>',
    '<text x="112" y="93" class="small" text-anchor="middle">FLOOR +8</text>',
    '<path d="M108 44L112 48L116 44L112 40Z" fill="none" stroke="#e7edf7" stroke-width="0.7"/>',
    f'<circle cx="{FIGURE_X+16}" cy="{280-FIGURE_Z}" r="3" fill="#ff717b"/>',
    f'<text x="{FIGURE_X+16}" y="{271-FIGURE_Z}" class="small" text-anchor="middle">RANGED</text>',
    f'<circle cx="{FIGURE2_X+16}" cy="{280-FIGURE2_Z}" r="3" fill="#ff717b"/>',
    f'<text x="{FIGURE2_X+27}" y="{278-FIGURE2_Z}" class="small">ARMORED</text>',
    '<path d="M53 240H59 M56 237V243" stroke="#90e7a2" stroke-width="1.4"/>',
    '<text x="62" y="242" class="small">REPAIR</text>',
    '<text x="16" y="274" class="small">Orange: automatic doors. Dashed: outward route; return the same way.</text>',
    '<text x="16" y="282" class="small">Red: guards remain in their rooms. Green: optional repair.</text>',
    '</svg>']
(ROOT/'assets/mission04-encounters.svg').write_text('\n'.join(map_svg)+'\n')
(ROOT.parent/'verification/mission04-encounters.svg').write_text('\n'.join(map_svg)+'\n')


def bytes_line(name,values):
    return name+': .byte '+','.join(str(x&255) for x in values)+'\n'

inc = (f'SCENE_POINT_COUNT={len(points)}\nSCENE_VERTEX_COUNT={len(vertices)}\n'
       f'SCENE_PROJECTILE_POINT={projectile_point}\nSCENE_PROJECTILE_VERTEX={projectile_vertex_start}\nSCENE_PROJECTILE_EDGE={projectile_edge_start}\n'
       f'SCENE_UPPER_CORRIDOR_MASK={UPPER_CORRIDOR_MASK}\n'
       f'SCENE_EDGE_COUNT={len(edges)}\nSCENE_FIGURE_POINT={figure_point}\n'
       f'SCENE_DOOR_POINT={door_point}\nSCENE_DOOR_POINT_END={door_point_end}\n'
       f'SCENE_DOOR_VERTEX={door_vertex_start}\nSCENE_DOOR_VERTEX_END={door_vertex_end}\n'
       f'SCENE_LOCK_POINT={lock_point_start}\nSCENE_LOCK_POINT_END={lock_point_end}\n'
       f'SCENE_LOCK_VERTEX={lock_vertex_start}\nSCENE_LOCK_VERTEX_END={lock_vertex_end}\n'
       f'SCENE_LOCK_EDGE={lock_edge_start}\nSCENE_LOCK_EDGE_END={lock_edge_end}\n'
       f'SCENE_DOOR_EDGE={door_edge_start}\nSCENE_DOOR_EDGE_END={door_edge_end}\n'
       f'SCENE_SIDE_DOOR_POINT={side_door_point}\nSCENE_SIDE_DOOR_POINT_END={side_door_point_end}\n'
       f'SCENE_SIDE_DOOR_VERTEX={side_door_vertex_start}\nSCENE_SIDE_DOOR_VERTEX_END={side_door_vertex_end}\n'
       f'SCENE_SIDE_DOOR_EDGE={side_door_edge_start}\nSCENE_SIDE_DOOR_EDGE_END={side_door_edge_end}\n'
       f'SCENE_EXIT_POINT={exit_point_start}\nSCENE_EXIT_POINT_END={exit_point_end}\n'
       f'SCENE_EXIT_VERTEX={exit_vertex_start}\nSCENE_EXIT_VERTEX_END={exit_vertex_end}\n'
       f'SCENE_EXIT_EDGE={exit_edge_start}\nSCENE_EXIT_EDGE_END={exit_edge_end}\n'
       f'SCENE_FIGURE_VERTEX={figure_vertex_start}\nSCENE_FIGURE_EDGE={figure_edge_start}\n'
       f'SCENE_FIGURE_VERTEX_END={figure_vertex_end}\nSCENE_FIGURE_EDGE_END={figure_edge_end}\n'
       f'SCENE_PICKUP_POINT={pickup_point_start}\nSCENE_PICKUP_VERTEX={pickup_vertex_start}\nSCENE_PICKUP_EDGE={pickup_edge_start}\n'
       f'SCENE_PICKUP_POINT_END={pickup_point_end}\nSCENE_PICKUP_VERTEX_END={pickup_vertex_end}\nSCENE_PICKUP_EDGE_END={pickup_edge_end}\n'
       f'SCENE_FIGURE2_POINT={figure2_point}\nSCENE_FIGURE2_VERTEX={figure2_vertex_start}\nSCENE_FIGURE2_EDGE={figure2_edge_start}\n'
       f'SCENE_FIGURE2_VERTEX_END={figure2_vertex_end}\nSCENE_FIGURE2_EDGE_END={figure2_edge_end}\n'
       f'SCENE_FIGURE_JOINT_COUNT={len(first_local)}\nSCENE_FIGURE_POSE_COUNT={len(first_poses)}\n'
       f'SCENE_OBSTACLE_EDGE={obstacle_start}\n'
       f'SCENE_OBSTACLE_VERTEX={obstacle_vertex_start}\n'
       f'SCENE_OBSTACLE_VERTEX_END={obstacle_vertex_end}\n'
       f'SCENE_MODULE_EDGE={module_edge_start}\nSCENE_MODULE_EDGE_END={module_edge_end}\n'
       f'SCENE_MODULE_VERTEX={module_vertex_start}\nSCENE_MODULE_VERTEX_END={module_vertex_end}\n'
       f'SCENE_KEYCARD_POINT={keycard_point_start}\nSCENE_KEYCARD_POINT_END={keycard_point_end}\n'
       f'SCENE_KEYCARD_VERTEX={keycard_vertex_start}\nSCENE_KEYCARD_VERTEX_END={keycard_vertex_end}\n'
       f'SCENE_KEYCARD_EDGE={keycard_edge_start}\nSCENE_KEYCARD_EDGE_END={keycard_edge_end}\n'
       f'FIGURE_RADIUS={FIGURE_RADIUS}\n'
       f'FIGURE_MIN_X={FIGURE_X-FIGURE_RADIUS}\nFIGURE_MAX_X={FIGURE_X+FIGURE_RADIUS}\n'
       f'FIGURE_MIN_Z={FIGURE_Z-FIGURE_RADIUS}\nFIGURE_MAX_Z={FIGURE_Z+FIGURE_RADIUS}\n')
# Diagnostic bounds let same-ROM fixtures isolate the seven icon strokes.
inc += ('.export SCENE_LOCK_POINT,SCENE_LOCK_POINT_END,SCENE_LOCK_VERTEX,SCENE_LOCK_VERTEX_END,SCENE_LOCK_EDGE,SCENE_LOCK_EDGE_END\n'
        '.export scene_point_rooms,scene_vertex_rooms,scene_edge_rooms\n')
inc += bytes_line('scene_point_x',[p[0] for p in points])
inc += bytes_line('scene_point_z',[p[1] for p in points])
inc += bytes_line('scene_vertex_point',vertex_points)
inc += bytes_line('scene_vertex_height',heights)
inc += bytes_line('scene_impact_height',[31,31,25,25])
inc += bytes_line('scene_impact_offset_lo',[-48,48,48,-48])
inc += bytes_line('scene_impact_offset_hi',[-1,0,0,-1])
# Runtime static offsets are needed only by the four flight vertices.
inc += bytes_line('scene_flight_offset_lo',[x*16 for x in offsets[projectile_vertex_start:]])
inc += bytes_line('scene_flight_offset_hi',[(x*16)>>8 for x in offsets[projectile_vertex_start:]])
inc += bytes_line('scene_pose_base',[i*len(first_local)-figure_vertex_start for i in range(len(first_poses))])
all_poses = first_poses + second_poses
second_pose_start = len(first_poses)*len(first_local)
assert sum(map(len, all_poses)) <= 256
inc += bytes_line('scene_pose2_base',[second_pose_start+i*len(second_local)-figure2_vertex_start for i in range(len(first_poses))])
inc += bytes_line('scene_pose_height',[height for pose in all_poses for offset,height in pose])
inc += bytes_line('scene_pose_offset_lo',[offset*16 for pose in all_poses for offset,height in pose])
inc += bytes_line('scene_pose_offset_hi',[(offset*16)>>8 for pose in all_poses for offset,height in pose])
inc += bytes_line('scene_edges_a',[e[0] for e in edges])
inc += bytes_line('scene_edges_b',[e[1] for e in edges])
inc += bytes_line('scene_edge_face_masks',face_masks)
inc += bytes_line('scene_portal_cell_mask',portal_masks)
inc += bytes_line('scene_point_rooms',point_rooms)
inc += bytes_line('scene_vertex_rooms',vertex_rooms)
inc += bytes_line('scene_edge_rooms',edge_rooms)
inc += bytes_line('scene_portal_room2_code',static_cell_codes[2])
inc += bytes_line('scene_portal_room_code',static_cell_codes[0])
inc += bytes_line('scene_portal_corridor_code',static_cell_codes[1])
inc += bytes_line('scene_portal_sidehall_code',static_cell_codes[3])
inc += bytes_line('scene_portal_cardroom_code',static_cell_codes[4])
(ROOT/'assets/scene.inc').write_text(inc)
vals = [int(math.floor(math.sin(i*math.pi/128)*4096+0.5)) for i in range(256)]
move = [int(math.floor(math.sin(i*math.pi/128)*128+0.5)) for i in range(256)]
tables = '; Scalar Q12 trigonometry and Q8.8 half-unit movement deltas.\n'
for name,values in [('scene_sin',vals),('scene_move',move)]:
    tables += bytes_line(name+'_lo',values)+bytes_line(name+'_hi',[x>>8 for x in values])
(ROOT/'assets/scene-tables.inc').write_text(tables)
assert len(points)<=46 and len(vertices)<=124 and len(edges)<=144, 'Stay within the accepted Mission03 geometry budget'
print(f'Mission04: {len(points)} shared XZ points, {len(vertices)} vertices, {len(edges)} edges; relay ranged, raised-core armored sentinel, optional repair; core shutdown/extraction marks.')
