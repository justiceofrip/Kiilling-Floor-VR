"""Author original, sleeve-free glove meshes in classic ActorX PSK/PSA.

Centimetres; weapon presentation axes: X forward, Y right, Z up.
The palm is the origin. Right palm faces -Y, left palm faces +Y. Fingers
extend +X and the thumb/index side is +Z, matching KF's authored pistol
hand rather than treating the raw OpenXR grip basis as a hand-mesh bind pose.
This is presentation geometry, not a change to tracked controller axes.
Format reference (layout only, no exporter code/assets copied):
https://github.com/gildor2/UEViewer/blob/master/Exporters/Psk.h
PSK reverses Y and triangle winding when imported into UE2.
"""
import math
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
DIGITS = ('Thumb', 'Index', 'Middle', 'Ring', 'Little')
LENGTHS = ((2.7, 2.2, 1.8), (3.3, 2.3, 1.8), (3.7, 2.5, 1.9),
           (3.4, 2.3, 1.8), (2.7, 1.8, 1.5))
BASES = ((3.4, -0.55, -0.8), (2.75, -0.05, 3.85), (0.95, 0.0, 4.35),
         (-0.95, -0.05, 4.05), (-2.65, -0.15, 3.25))

def pack(fmt, *values):
    return struct.pack('<' + fmt, *values)

def chunk(tag, size=0, rows=()):
    rows = list(rows)
    assert all(len(row) == size for row in rows)
    return pack('20siii', tag.encode(), 2003321, size, len(rows)) + b''.join(rows)

def author(left):
    sign = -1 if left else 1
    points, uvs, weights, faces, bones = [], [], [], [], [('Palm', 0, (0, 0, 0))]
    # Elliptical ring lofts with smooth knuckle taper and real cylindrical UVs.
    def loft(rings, bone, material, sides=14):
        start = len(points)
        n_rings = max(1, len(rings) - 1)
        for r_idx, (z, cx, cy, rx, ry) in enumerate(rings):
            v_coord = r_idx / n_rings
            for j in range(sides):
                angle = 2 * math.pi * j / sides
                points.append((cx + rx * math.cos(angle), sign * (cy + ry * math.sin(angle)), z))
                uvs.append((j / sides, v_coord))
                weights.append(bone)
        for ring in range(len(rings)-1):
            for j in range(sides):
                a = start + ring*sides+j
                b = start + ring*sides+(j+1)%sides
                c, d = b+sides, a+sides
                faces.extend(((a,b,c,material),(a,c,d,material)))
        for ring, reverse in ((0,True),(len(rings)-1,False)):
            z,cx,cy,_,_ = rings[ring]
            centre=len(points);points.append((cx,sign*cy,z));uvs.append((0.5, 0.0 if ring == 0 else 1.0));weights.append(bone)
            for j in range(sides):
                a=start+ring*sides+j;b=start+ring*sides+(j+1)%sides
                faces.append((centre,b,a,material) if reverse else (centre,a,b,material))
    # Contoured anatomical tactical palm, snug wrist cuff, and carbon knuckle bridge.
    loft([(-5.6,0.0,0.0,2.35,0.92),(-4.4,0.05,-0.04,2.65,1.12),(-1.8,0.12,-0.08,3.45,1.32),
          (1.6,0.08,-0.05,3.72,1.26),(3.5,0.05,0.0,3.42,0.96),(4.05,0.0,0.0,2.95,0.62)],0,0,16)
    # Wrist strap cuff
    loft([(-6.0,0.0,0.0,2.45,1.02),(-5.75,0.0,0.0,2.72,1.24),(-4.65,0.0,0.0,2.78,1.28),
          (-4.4,0.0,0.0,2.52,1.08)],0,1,16)
    # Subtle sculpted dorsal knuckle guard
    loft([(-1.8,0.10,1.02,2.55,0.26),(-1.0,0.10,1.18,2.95,0.38),(2.0,0.08,1.16,3.15,0.36),
          (2.9,0.06,0.96,2.85,0.24)],0,1,14)
    # Thenar thumb-base muscle pad connecting thumb cleanly to the palm
    loft([(-1.8,2.25,-0.45,1.35,0.88),(-1.1,2.75,-0.55,1.25,0.84),(-0.35,3.20,-0.58,1.02,0.74)],0,0,12)
    for finger,(name,lengths,base) in enumerate(zip(DIGITS,LENGTHS,BASES)):
        x,y,z=base
        radius=(0.86,0.78,0.82,0.76,0.66)[finger]
        parent=0
        for joint,length in enumerate(lengths):
            bone=len(bones)
            offset=(x,sign*y,z) if joint==0 else (0,0,lengths[joint-1])
            bones.append((name+str(joint+1),parent,offset))
            r=radius*(1-0.13*joint)
            tip_taper = 0.56 if joint == 2 else 0.72
            loft([(z-0.28,x,y,0.72*r,0.68*r),(z+0.12,x,y,0.98*r,0.92*r),
                  (z+length*0.55,x,y,0.92*r,0.86*r),
                  (z+length-0.22,x,y,0.84*r,0.78*r),(z+length+0.14,x,y,tip_taper*r,tip_taper*r)],bone,0,12)
            # Low-profile knuckle armor strip on proximal & middle phalanges
            if joint < 2:
                loft([(z+0.14,x,y+0.58*r,0.58*r,0.14*r),(z+0.36,x,y+0.68*r,0.64*r,0.20*r),
                      (z+length*0.62,x,y+0.62*r,0.52*r,0.16*r)],bone,1,10)
            parent=bone;z+=length
    # The loft helper authors fingers along Z. Re-express that geometry in
    # the native weapon frame: fingers +X, thumb side +Z. Swapping X/Z is
    # a reflection, so flip winding too; do not reflect actor/controller poses.
    points=[(z,y,x) for x,y,z in points]
    bones=[(name,parent,(z,y,x)) for name,parent,(x,y,z) in bones]
    # UE import mirrors PSK Y; cancel it here. Reverse triangles for the
    # left-hand authoring, anatomical X/Z swap, and format conversion.
    ps_points=[(x,-y,z) for x,y,z in points]
    wedges=[];triangles=[]
    for a,b,c,material in faces:
        if left:a,b=b,a
        a,b=b,a  # Anatomical X/Z reflection.
        a,b=b,a  # PSK Y reflection.
        first=len(wedges)
        for index in (a,b,c):
            u,v=uvs[index]
            wedges.append(pack('IffBBH',index,u,v,material,0,0))
        triangles.append(pack('HHHBBI',first,first+1,first+2,material,0,1))
    bone_rows=[]
    for index,(name,parent,(x,y,z)) in enumerate(bones):
        children=sum(i!=index and b[1]==index for i,b in enumerate(bones))
        bone_rows.append(pack('64sIii11f',name.encode(),0,children,parent,0,0,0,-1,x,-y,z,0,0,0,0))
    mesh=chunk('ACTRHEAD')+chunk('PNTS0000',12,(pack('3f',*v) for v in ps_points))
    mesh+=chunk('VTXW0000',16,wedges)+chunk('FACE0000',12,triangles)
    mesh+=chunk('MATT0000',88,(pack('64siIiIii',name.encode(),i,0,0,0,0,0) for i,name in enumerate(('Glove','Padding'))))
    mesh+=chunk('REFSKELT',120,bone_rows)
    mesh+=chunk('RAWWEIGHTS',12,(pack('fii',1,index,bone) for index,bone in enumerate(weights)))
    anim=chunk('ANIMHEAD')+chunk('BONENAMES',120,bone_rows)
    info=pack('64s64s4i3f3i',b'Idle',b'None',len(bones),1,0,len(bones),0,1,30,0,0,1)
    anim+=chunk('ANIMINFO',168,[info])
    anim+=chunk('ANIMKEYS',32,(pack('8f',x,-y,z,0,0,0,-1,1) for _,_,(x,y,z) in bones))
    assert len(points)<65536 and len(wedges)<65536 and len(bones)==16
    assert max(abs(v) for p in points for v in p)<20
    return mesh,anim,dict(vertices=len(points),triangles=len(faces),bones=len(bones))

def main():
    folder=ROOT/'unrealscript/KFVRGameplay/Models';folder.mkdir(parents=True,exist_ok=True)
    for left in (False,True):
        name='KFVRGlove'+('Left' if left else 'Right')
        mesh,anim,stats=author(left)
        (folder/(name+'.psk')).write_bytes(mesh)
        (folder/(name+'.psa')).write_bytes(anim)
        print(name,stats)

if __name__=='__main__':main()
