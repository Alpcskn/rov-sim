"""ROVLab Keşif. Run blender -b --factory-startup --python tools/blender/kesif/build.py
Optionally append -- followed by selected asset IDs. Coordinates in Godot metres."""
import bpy, bmesh, numpy as np, json, sys, random
from mathutils import Vector as V
from math import pi, tau, sin, cos, sqrt
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = HERE / 'kaynak'
OUT.mkdir(exist_ok=True)
GLB = ROOT / 'assets/models'
selected = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
palette = dict(iron='344553', steel='8b9ea7', white='edf0dc', teal='0b838e', orange='fc6119',
    navy='122843', blue='14659d', lemon='ffca18', red='c93827', black='18232b',
    sand='b6a37b', mud='766649', slate='484963', basalt='394752', granite='767f75',
    moss='475e41', weed='69924d', coral='dc7350', reef='9e4950', chalk='cab691',
    timber='624333', concrete='949991', bronze='b18241', rust='ab4f30', enamel='16767e',
    glow='77fff1', light='ffbc5c', glass='214659', rubber='15202b')
stone = {'sand','mud','slate','basalt','granite','moss','chalk','concrete','timber'}
def start(key, is_rov=False):
    global bins, rng, scale, mats, uid, base
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version=0
    uid=key
    bins={}; mats={}; base=None
    rng=random.Random(key)
    scale=9 if is_rov else .36

def mat(name):
    if name in mats: return mats[name]
    m=bpy.data.materials.new('Ksf_'+name)
    mats[name]=m
    m.use_nodes=True
    tree=m.node_tree
    p=tree.nodes.get('Principled BSDF')
    color=np.array(list(bytes.fromhex(palette[name])))/255
    linear=tuple(color**2.2)+(1,)
    m.diffuse_color=linear
    p.inputs['Base Color'].default_value=linear
    p.inputs['Roughness'].default_value=.83 if name in stone else .36
    if name in ('iron','steel','bronze','glass','rust'): p.inputs['Metallic'].default_value=.65
    if name in ('glow','light'):
        p.inputs['Emission Color'].default_value=linear
        p.inputs['Emission Strength'].default_value=3.8
        return m
    if name not in stone|{'rust','enamel','orange','teal','white','iron','blue','lemon','navy','red'}:
        return m
    # Seamless octave noise, wave ripples, oxidation and chipped paint. Pack into both files.
    N=256
    y,x=np.mgrid[:N,:N]/N
    r=np.random.default_rng(int(palette[name],16))
    def noise(freq, fy=None):
        fy=fy or freq
        a=r.normal(size=(fy,freq))
        ix=(x*freq).astype(int); iy=(y*fy).astype(int)
        u=x*freq-ix; v=y*fy-iy
        u=u*u*(3-2*u); v=v*v*(3-2*v)
        return ((1-u)*a[iy,ix]+u*a[iy,(ix+1)%freq])*(1-v)+((1-u)*a[(iy+1)%fy,ix]+u*a[(iy+1)%fy,(ix+1)%freq])*v
    f=noise(5)*.45+noise(12)*.35+noise(44)*.24+noise(128)*.21
    grain=r.normal(size=f.shape)
    if name in stone:
        value=1+f*.18+grain*.067
        if name in ('sand','mud'): value+=np.sin(tau*12*y+np.sin(tau*x*2)+f)*.08
        if name=='timber': value+=noise(6,77)*.17
        rgb=value[:,:,None]*color
    else:
        wear=f+.24*noise(65,4)+grain*.12
        k=np.clip((wear-(.05 if name=='rust' else .64 if name=='enamel' else 1.26))*3,0,1)[:,:,None]
        rgb=color*(1+f*.085+grain*.033)[:,:,None]*(1-k)+k*[.28,.225,.17]
    image=bpy.data.images.new('Ksf_'+name+'_base',width=N,height=N,alpha=False)
    data=np.ones((N,N,4),np.float32)
    data[:,:,:3]=np.clip(rgb,0,1)**1.35
    image.pixels.foreach_set(data.ravel()); image.update(); image.pack()
    t=tree.nodes.new('ShaderNodeTexImage'); t.image=image; t.location=(-380,230)
    tree.links.new(t.outputs['Color'],p.inputs['Base Color'])
    return m

def geo(name, color, vs, fs):
    v,f=bins.setdefault((name,color),([],[]))
    j=len(v)
    v.extend((x,-z,y) for x,y,z in vs)
    f.extend([i+j for i in face] for face in fs)

def bridge(n):
    return [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]+[list(range(n)),list(range(n,2*n))]
def poly(name,c,pts,d):
    geo(name,c,pts+[V(p)+V(d) for p in pts],bridge(len(pts)))
def box(name,c,p,s):
    x,y,z=p; a,b,h=(k/2 for k in s)
    poly(name,c,[(x+i*a,y-b,z+j*h) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],(0,b*2,0))
def beam(name,c,a,b,r,n=12,r2=None):
    a,b=V(a),V(b); w=(b-a).normalized()
    u=w.orthogonal().normalized(); v=w.cross(u)
    geo(name,c,[p+radius*(u*cos(i*tau/n)+v*sin(i*tau/n)) for p,radius in [(a,r),(b,r if r2 is None else r2)] for i in range(n)],bridge(n))
def post(name,c,x,z,y1,y2,r,n=24,r2=None):
    beam(name,c,(x,y1,z),(x,y2,z),r,n,r2)
def path(name,c,pts,r,n=10):
    for a,b in zip(pts,pts[1:]): beam(name,c,a,b,r,n)
def ring(name,c,p,R,r,axis='y',steps=48):
    def pt(t):
        a,b=R*cos(t),R*sin(t)
        return V(p)+V((a,0,b) if axis=='y' else (a,b,0) if axis=='z' else (0,a,b))
    path(name,c,[pt(tau*i/steps) for i in range(steps+1)],r,8)
def assemble(vehicle=False):
    for (name,color),(vs,fs) in bins.items():
        mesh=bpy.data.meshes.new(name+'_'+color)
        mesh.from_pydata(vs,[],fs)
        bm=bmesh.new(); bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
        bm.to_mesh(mesh); bm.free(); mesh.update()
        uv=mesh.uv_layers.new(name='Planar')
        for f in mesh.polygons:
            k=max(range(3),key=lambda i:abs(f.normal[i]))
            i,j=((1,2),(0,2),(0,1))[k]
            for idx in f.loop_indices:
                p=mesh.vertices[mesh.loops[idx].vertex_index].co
                if name=='SeabedTerrain':
                    uv.data[idx].uv=(.245*p[i]+.21*sin(p[j]*.43),.25*p[j]+.18*sin(p[i]*.38)+.11*cos(p[j]*.83))
                else:
                    uv.data[idx].uv=(p[i]*scale,p[j]*scale)
        ob=bpy.data.objects.new(mesh.name,mesh)
        bpy.context.collection.objects.link(ob)
        if base: ob.parent=base
        mesh.materials.append(mat(color))
        if vehicle and name.startswith(('Panel','Guard','Chine','Fin')):
            mod=ob.modifiers.new('Edge roll','BEVEL')
            mod.width=.0014; mod.segments=3; mod.limit_method='ANGLE'
    bins.clear()

def finish(vehicle=False):
    assemble(vehicle)
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.update()
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                space=area.spaces.active
                space.shading.color_type='MATERIAL'
                space.region_3d.view_distance=1.25 if vehicle else 42
                if not vehicle: space.region_3d.view_location=(0,4,-5)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(uid+'.blend')),compress=True)
    target=GLB/('rovs' if vehicle else 'environments')/((uid if vehicle else 'env_'+uid)+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_apply=True,
        export_yup=True,export_animations=False,export_lights=False,export_cameras=False)
    print('CREATED',uid,target.stat().st_size,flush=True)

def badge(name,body,p,rot,size,ink='white'):
    cv=bpy.data.curves.new(name,'FONT')
    cv.body=body; cv.size=size; cv.align_x='CENTER'; cv.align_y='CENTER'; cv.extrude=.006*size
    ob=bpy.data.objects.new(name,cv); bpy.context.collection.objects.link(ob)
    x,y,z=p; ob.location=(x,-z,y); ob.rotation_euler=(pi/2,0,rot)
    cv.materials.append(mat(ink))
    if base: ob.parent=base
    bpy.context.view_layer.objects.active=ob; ob.select_set(True)
    bpy.ops.object.convert(target='MESH'); ob.select_set(False)

def piko():
    # Wrap-around lens bumper, twin skid loops and upper crash cage
    ring('GuardLens','orange',(0,.004,-.09),.061,.004,'z',32)
    for s in (-1,1):
        x=.067*s
        for d in [-1,1]:
            beam('Clamp','steel',(.042*s,.004+d*.042,-.077),(.043*s,.004+d*.043,-.093),.0045,8)
        beam('Fastener','steel',(.049*s,-.043,-.072),(.05*s,-.043,-.085),.005,8)
        path('GuardSkid','navy',[(.05*s,-.043,-.083),(x,-.098,-.093),(x,-.098,.077),(.055*s,-.045,.081)],.005)
        box('ChineHeel','rubber',(x,-.102,0),(.017,.009,.146))
        path('GuardCrown','orange',[(x,.001,-.07),(.075*s,.067,-.054),(.074*s,.091,-.016),
                 (.074*s,.091,.047),(.075*s,.053,.071),(x,.002,.075)],.005)
        for z in [-.045,.05]:
            beam('Brace','steel',(s*.046,.06,z),(.075*s,.065,z),.003)
        box('PanelPiko','navy',(.075*s,.073,.007),(.006,.028,.082))
        badge('PikoID','P-04',(.0785*s,.073,.007),s*pi/2,.019)
    beam('GuardCross','orange',(-.067,-.098,-.092),(.067,-.098,-.092),.004)

def marti():
    for s in [-1,1]:
        x=.174*s
        poly('PanelShoulder','white',[(x,y,z) for z,y in [(-.215,.08),(-.188,.114),(.175,.114),(.22,.071),(.08,.04),(-.09,.04)]],(.009*s,0,0))
        for z in [-.19,.19,0]:
            beam('Spacer','steel',(.16*s,.076,z),(.188*s,.076,z),.007,8)
        path('GuardBow','blue',[(.083*s,.077,-.22),(.186*s,.078,-.232),(.19*s,.076,-.212),(.19*s,.076,.2),(.16*s,.068,.217)],.008)
        path('GuardKeel','blue',[(x,-.072,-.188),(x,-.128,-.156),(x,-.128,.165),(x,-.07,.192)],.008)
        for z in [-.107,.107]:
            beam('SkidClip','steel',(.159*s,-.124,z),(.18*s,-.124,z),.009,8)
        box('PanelSerial','navy',(.175*s,-.04,0),(.014,.078,.169))
        badge('MartiID','MARTI  /  06',(.183*s,-.036,0),s*pi/2,.024)
        for j in range(4):
            box('PanelDash','lemon',(.183*s,-.062,-.057+j*.014),(.003,.007,.01))

def akin():
    from mathutils import Quaternion
    from math import atan2
    # Keep the two original bow wells. Replace the aft tunnel bay with a sealed fairing.
    retired=('Mount_M1_', 'Mount_M2_', 'Mount_M4_', 'Mount_M6_', 'TunSpacer_M4_', 'TunSpacer_M6_',
             'Cable_M','SternPylon_', 'SternPad_', 'FinPiv_', 'Bay_AftTunnels')
    for o in list(base.children):
        if o.name.startswith(retired):
            for child in list(o.children_recursive):
                bpy.data.objects.remove(child,do_unlink=True)
            bpy.data.objects.remove(o,do_unlink=True)
        elif o.name.startswith('NavLED_'):
            o.location.z = -.039
            o.location.x *= .955
    for o in list(base.children_recursive):
        o.name=o.name.replace('M3_FwdLat','M5_FwdLat').replace('M5_FwdVert','M6_FwdVert')
    beam('DryTail','navy',(0,0,.052),(0,0,.255),.106,96)
    for z in (.072,.228):
        beam('TailBand','lemon',(0,0,z-.004),(0,0,z+.004),.1067,96)
    # Bring across only the UTRAS assemblies, preserving the separate animated rotors.
    before=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(GLB/'rovs'/'golyat8_utras.glb'))
    donor=set(bpy.data.objects)-before
    for m in bpy.data.materials:
        if m.name.startswith('Utras_'):
            c='red' if 'Red' in m.name else 'iron' if 'Gunmetal' in m.name else 'black'
            m.diffuse_color=tuple((np.array(list(bytes.fromhex(palette[c])))/255)**2.2)+(1,)
            if m.use_nodes: m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=m.diffuse_color
    for i,(suffix,s,h) in enumerate([('FR',1,1),('FL',-1,1),('RR',1,-1),('RL',-1,-1)],1):
        old='M%d_%s'%(i,suffix)
        new='M%d_Utras'%i
        pod=bpy.data.objects['Mount_'+old]
        pod.parent=base
        for o in [pod]+list(pod.children_recursive):
            donor.remove(o)
            o.name=o.name.replace(old,new)
        x,y,z=.129*s,.075*h,.390
        pod.location=(x,-z,y)
        pod.rotation_mode='QUATERNION'
        pod.rotation_quaternion=Quaternion((0,-1,0),atan2(x,-y))
        # Swept supports meet the inboard motor foot, outside the duct bore.
        pts=[(.058,.276),(.085,.292),(.096,.365),(.095,.405),(.079,.404),(.048,.339)]
        poly('FinStrut','navy',[(s*u,h*u*.582-.006,w) for u,w in pts],(0,.012,0))
        beam('FinRail','lemon',(.081*s,.047*h,.292),(.091*s,.053*h,.375),.005)
        beam('MotorFoot','steel',(.075*s,.043*h,.394),(.081*s,.047*h,.394),.017,16)
        path('Harness','rubber',[(.065*s,.043*h,.27),(.065*s,.047*h,.315),(.075*s,.048*h,.37)],.004)
        ring('NozzleRim','lemon',(x,y,z+.032),.0598,.0024,'z',64)
        ring('Intake','steel',(x,y,z-.018),.0594,.0016,'z',64)
    for o in donor:
        bpy.data.objects.remove(o,do_unlink=True)
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    for s in (-1,1):
        # Thin stabilizers between upper and lower jets, with port/starboard tip colours.
        pts=[(.07,.259),(.111,.281),(.165,.369),(.136,.402),(.044,.364)]
        poly('FinSweep','navy',[(s*x,-.004,z) for x,z in pts],(0,.008,0))
        beam('FinEdge','lemon',(.105*s,0,.28),(.164*s,0,.37),.005)
        beam('FinTip','teal' if s>0 else 'red',(.164*s,0,.37),(.136*s,0,.402),.005)
        badge('QuadID','U T R A S   /   4',(.107*s,0,.15),s*pi/2,.017,'white')
        # Outer ducts extend below the old runners. Set the hull on four rubber shoes.
        for z in (-.172,.172):
            box('PanelSkidFoot','rubber',(.068*s,-.135,z),(.020,.014,.072))
            box('PanelSkidClip','steel',(.068*s,-.126,z),(.022,.008,.036))
        x=.069*s
        path('ChineSpine','lemon',[(.05*s,.067,-.324),(x,.09,-.26),(x,.09,.255),(.053*s,.07,.312)],.007)
        for z in (-.257,-.051,.052,.255):
            beam('Spar','steel',(.061*s,.07,z),(x,.091,z),.009,8)
        box('PanelMark','navy',(.106*s,0,0),(.009,.069,.087))
        badge('AkinID','A / 6',(.111*s,0,0),s*pi/2,.026,'lemon')
    ring('GuardNose','lemon',(0,0,-.357),.078,.005,'z')

def atlas():
    for s in [-1,1]:
        x=.313*s
        path('GuardLift','orange',[(x,.043,-.344),(x,.186,-.279),(x,.2,-.243),
             (x,.2,.242),(x,.18,.301),(x,.053,.342)],.012)
        for z in [-.22,0,.22]:
            beam('Leg','steel',(.291*s,.069,z),(x,.19,z),.011)
            beam('Foot','iron',(.286*s,-.14,z),(x,-.163,z),.014)
            box('PanelHeel','rubber',(x,-.172,z),(.037,.019,.11))
        box('ChineSkid','orange',(x,-.153,0),(.025,.025,.68))
        for k in [-1,1]:
            beam('GuardFork','orange',(x,-.154,k*.324),(s*.287,-.09,k*.353),.014)
            beam('Brace','iron',(x,.133,k*.085),(x,.194,k*.17),.012)
            for j in range(3):
                beam('Band','white',(x,.2,k*(.17+j*.025)),(x,.2,k*(.184+j*.025)),.013)
        for d in (-1,1):
            # Finish rail ends with end caps and positive frame attachments.
            beam('EndCap','rubber',(x,.069,d*.335),(x,.035,d*.35),.014)
            beam('Brace','steel',(.287*s,.081,.327*d),(x,.079,.331*d),.009)
            beam('EndCap','rubber',(.294*s,-.108,d*.345),(.282*s,-.082,d*.357),.016)
        box('PanelAtlas','navy',(x,.128,0),(.018,.122,.25))
        badge('AtlasID','ATLAS   08',(.323*s,.146,0),s*pi/2,.04)
        badge('AtlasClass','D E E P   /   4 0 0',(.323*s,.101,0),s*pi/2,.021,'orange')
    box('PanelVisor','orange',(0,.128,-.365),(.329,.021,.035))
    for i in range(-4,5):
        box('VisorSlash','black',(.034*i,.129,-.383),(.014,.018,.002))

hulls={'piko4':('mantis4_m100','MANTIS4_Root',piko,'orange'),
       'marti6':('kobra6_mitras_std','KOBRA6_Root',marti,'white'),
       'akin6':('enginx_mitras','ENGINX_Root',akin,'lemon'),
       'atlas8':('golyat8_utras','GOLYAT8_Root',atlas,'teal')}
for key,(src,parent,draw,colour) in (hulls.items() if __name__=="__main__" else ()):
    if selected and key not in selected: continue
    start(key,True)
    bpy.ops.import_scene.gltf(filepath=str(GLB/'rovs'/(src+'.glb')))
    base=bpy.data.objects[parent]
    bpy.ops.object.select_all(action='DESELECT')
    # Give legacy materials useful swatches for Blender's solid view.
    for m in bpy.data.materials:
        c=next((v for k,v in [('Foam',colour),('Lens','glass'),('Red','red'),('LED','white'),
            ('Carbon','black'),('Rubber','rubber'),('Steel','steel'),('Silver','steel'),
            ('Black','black'),('Titanium','steel'),('Acrylic','glass'),('Blue','blue')] if k in m.name),'iron')
        m.diffuse_color=tuple((np.array(list(bytes.fromhex(palette[c])))/255)**2.2)+(1,)
        if m.use_nodes:
            p=m.node_tree.nodes.get('Principled BSDF')
            if p: p.inputs['Base Color'].default_value=m.diffuse_color
    draw(); finish(True)

# Metres in Godot coordinates. Keep the old approach and its photo targets
# level, then open into site-specific channels. Mirror in UnderwaterWorld._rim.
X0, X1, Z0, Z1 = -120, 120, -135, 75
# Extra depth, channel direction, outer stations (ordered clockwise).
routes = {
    'fener_burnu': (9, .4, [(-50,32),(-91,-25),(-48,-91),(34,-111),(92,-44),(68,38)],
        ['Mendirek başı','Batı geçidi','Dış resif','Fener ikmal rıhtımı','Doğu geçidi','Sığlık işareti']),
    'sedef_batigi': (14,1.7,[(-62,46),(-93,-44),(-41,-107),(49,-93),(88,-21),(64,43)],
        ['Dağılan yük','Kırık omurga','Kargo vinci','Makine dairesi','İkinci enkaz','Kıç bocurgatı']),
    'poyraz': (12,.05,[(-68,39),(-68,-39),(-68,-111),(68,-111),(68,-39),(68,39)],
        ['Batı şalt platformu','Batı trafo hattı','Kuzeybatı ayağı','Kuzeydoğu ayağı','Doğu trafo hattı','Doğu şalt platformu']),
    'ag_koyu': (7,2.1,[(-55,44),(-95,-36),(-47,-103),(37,-86),(94,-51),(66,37)],
        ['Yem dubası','Açık ağ','Yavru balık havuzu','Dip demiri','Dış ağ','Servis dubası']),
    'mermer_gecidi': (11,1.2,[(-58,37),(-83,-37),(-43,-101),(26,-111),(83,-54),(84,28)],
        ['Kıyı revakı','Çifte kapı','Kuzey tapınağı','Ana sunak','Su kemeri','Doğu galerisi']),
    'bazalt': (24,2.8,[(-69,30),(-91,-50),(-52,-107),(29,-115),(91,-60),(62,37)],
        ['Batı termal bacası','Prizma vadisi','Fay gözcüsü','Derin kuyu','Kristal boğaz','Doğu termal bacası']),
    'sogut_koprusu': (8,1.55,[(-82,38),(-92,-31),(-72,-104),(61,-102),(94,-37),(68,43)],
        ['Batı iskele','Çökük tabliye','Kuzey köprü ayağı','Eski köprü','Taşkın bendi','Doğu iskele'])
}
def floor(x,z):
    r=max(abs(x),abs(z+6))
    rim=max(0,min(1,(r-16)/14))*(1.9+.9*sin(x*.46)+.6*cos(z*.71))
    t=max(0,min(1,(r-25)/23))
    if t == 0: return bed+rim
    across=x*cos(phase)+z*sin(phase)
    along=z*cos(phase)-x*sin(phase)
    depth=.49+.29*sin(.067*across+.9*sin(.041*along))+.16*cos(.082*along)+.06*sin(.39*x+.21*z)
    return bed+rim*(1-t)-drop*depth*t

def rock(x,y,z,r,h,c):
    n=7; a=rng.random()*tau
    pts=[]
    for j in range(n):
        t=a+j*tau/n
        rad=r*rng.uniform(.68,1.15)
        pts.append(V((rad*cos(t),0,rad*sin(t)*.77)))
    verts=[V((x,y+h*d,z))+p*rng.uniform(.82,1.14)*s for d,s in [(-.4,.83),(.34,1),(.85,.58)] for p in pts]
    faces=bridge(n)[:n]+[[i+n for i in f] for f in bridge(n)[:n]]+[list(range(n)),list(range(n*2,n*3))]
    geo('Outcrops',c,verts,faces)

def terrain(surface):
    v=[]; f=[]
    stride=X1-X0+1
    for z in range(Z0,Z1+1):
        for x in range(X0,X1+1):
            k=len(v)
            v.append((x,floor(x,z),z))
            if x>X0 and z>Z0:
                f.extend([(k-stride-1,k-1,k),(k-stride-1,k,k-stride)])
    geo('SeabedTerrain',surface,v,f)
    for i in range(155):
        x=rng.uniform(-30,30); z=rng.uniform(-36,24)
        r=rng.uniform(.35,2.3) if max(abs(x),abs(z+6))>16 else rng.uniform(.06,.39)
        rock(x,floor(x,z)-.12*r,z,r,r*rng.uniform(.63,1.5),rng.choice(['slate','granite','basalt']))
    for i in range(220):
        x=rng.uniform(-24,24); z=rng.uniform(-25,15)
        if abs(x)<2 and z>2: continue
        y=floor(x,z)-.04
        c=rng.choice(['moss','weed','moss','weed'] if surface!='slate' else ['coral','reef'])
        for j in range(6):
            a=rng.random()*tau; h=rng.uniform(.19,.8)
            p=V((x+.16*cos(a),y,z+.16*sin(a)))
            u=V((.033*sin(a),0,-.033*cos(a)))
            b=p+V((.12*cos(a),h*.54,.12*sin(a)))
            tip=p+V((.19*cos(a)+.1,h,.18*sin(a)))
            geo('StripeGrass',c,[p-u,p+u,b+u,b-u,tip],[(0,1,2,3),(3,2,4)])
    # Launch mat, graduated runway and paired lights
    box('Dock','iron',(0,bed+.075,8),(5,.15,4))
    for s in (-1,1):
        box('Dock','lemon',(2.25*s,bed+.16,8),(.12,.025,3.9))
        for i in range(7):
            box('Dock','white',(1.8*s,bed+.16,6.5+i*.5),(.33,.025,.09))
        for z in [6.2,9.8]:
            post('Dock','iron',s*2.33,z,bed,bed+.61,.084)
            post('Beacon','glow',s*2.33,z,bed+.61,bed+.71,.076)

def target(label,x,y,z):
    no=len(targets)+1
    targets[label]=dict(pos=[x,y,z+.125],normal=[0,0,1],type='inspection')
    box('Instrument','iron',(x,y,z-.042),(.7,.55,.24))
    box('Instrument','orange',(x,y,z+.08),(.64,.47,.03))
    box('Instrument','navy',(x,y,z+.098),(.49,.32,.02))
    badge('StripeCode','0'+str(no),(x,y,z+.112),0,.28)
    for s in (-1,1):
        for t in (-1,1):
            beam('Bolt','steel',(x+.28*s,y+.18*t,z+.087),(x+.28*s,y+.18*t,z+.107),.024,6)
    box('Beacon','glow',(x,y+.24,z+.1),(.22,.035,.04))
    lamps.append([x,y+.65,z+1.35])

def fener():
    # A line of cable clips takes a lead from the lamps to the gallery.
    for s in [-1,1]:
        post('Lead','black',s*.84,.23,bed+.48,.56,.054)
        for j in range(7):
            box('Clamp','bronze',(s*.84,bed+.8+j*1.12,.22),(.2,.08,.21))
    for i in range(14):
        for j in range(18):
            a=tau*(j+i*.5)/18
            q=3.3+.016*rng.random()
            pts=[(r*cos(t),bed+i*.6-.05,-3+r*sin(t)) for t,r in [(a,q),(a+.345,q),(a+.345,2.67),(a,2.67)]]
            poly('Masonry',rng.choice(['granite','concrete','concrete']),pts,(0,.59,0))
    for y in [bed+.14,bed+1.8,bed+5.4,.2]:
        ring('Foundation','rust',(0,y,-3),3.35,.091)
    post('Foundation','concrete',0,-3,-.14,.63,3.66,48)
    for j in range(6):
        post('Tower','white' if j%2 else 'red',0,-3,.63+j*1.32,.63+(j+1)*1.32,2.21-j*.17,40,2.04-j*.17)
    post('Balcony','iron',0,-3,8.55,8.83,1.87,32)
    post('Lantern','light',0,-3,8.83,10.2,1.12)
    post('Roof','red',0,-3,10.2,11.45,1.58,24,.05)
    for j in range(16):
        a=tau*j/16
        post('Rail','iron',1.8*cos(a),-3+1.8*sin(a),8.79,9.75,.037,8)
    ring('Rail','iron',(0,9.75,-3),1.8,.04)
    for s in [-1,1]:
        for i in range(34):
            x=s*rng.uniform(3.5,13); z=rng.uniform(-14,3)
            rock(x,bed,z,rng.uniform(.6,2.3),rng.uniform(.7,4.2),'granite')
        post('Ladder','bronze',s*.32,.45,bed+.45,.95,.042)
    for j in range(23):
        y=bed+.71+j*.36
        beam('Ladder','bronze',(-.32,y,.46),(.32,y,.46),.034)
    for x,y,lab in [(-1.32,-4.6,'Batı ankrajı'),(1.35,-6.74,'Doğu ankrajı'),(2.38,-1.91,'Üst kuşak')]:
        face=-3+sqrt(3.34**2-(abs(x)-.35)**2)
        box('Standoff','iron',(x,y,face-.31),(.42,.26,.61))
        target(lab,x,y,face)

def sedef():
    b=bed
    # Port and starboard strakes taper toward a high bow. Leave the hold open.
    stations=[(-11,1.68,2.85),(-8,2.53,3.1),(5,2.53,3.1),(8,1.9,3.66),(11,.13,4.05)]
    def p(x,y,z): return (x,b+y,z-3)
    for s in [-1,1]:
        for (x,w,h),(xx,ww,hh) in zip(stations,stations[1:]):
            for color,u,v in [('rust',0,.58),('enamel',.58,.91),('chalk',.91,1)]:
                pts=[p(a,ht*t,s*d*(.79+.21*t)) for a,d,ht,t in [(x,w,h,u),(x,w,h,v),(xx,ww,hh,v),(xx,ww,hh,u)]]
                poly('Hull',color,pts,(0,0,-.11*s))
            beam('Bulwark','iron',p(x,h,s*w),p(xx,hh,s*ww),.091)
        for x in range(-7,6):
            beam('Frame','rust',p(x,0,s*1.9),p(x,3.1,s*2.39),.065)
            if -3<=x<=4:
                box('Coaming','timber',p(x,3,s*2.04),(.99,.13,.74))
    box('Transom','rust',p(-11,1.41,0),(.14,3,3.34))
    box('Deck','iron',p(-7.27,2.95,0),(6.5,.18,4.22))
    box('Bridge','chalk',p(-6.6,4.04,0),(4.4,2.17,3.88))
    box('Bridge','enamel',p(-6.6,5.21,0),(5,.23,4.46))
    for i in range(5):
        box('Wheelhouse','glass',p(-8.29+i*.85,4.43,1.951),(.64,.72,.065))
    post('Funnel','rust',-7.6,-3,b+5.25,b+7.7,.63)
    post('Funnel','black',-7.6,-3,b+7.7,b+8,.65)
    for x in [-4,5]:
        post('Mast','rust',x,-3,b,b+7,.1)
        beam('Stay','iron',p(x,6.93,0),p(x+2,3,-1.9),.028)
        beam('Stay','iron',p(x,6.93,0),p(x-2,3,1.9),.028)
    for x in [-2,1,3]:
        for z in [-.8,.8]:
            box('Crate','timber',p(x,.62,z),(1.44,1.2,1.43))
            for o in [-.5,.5]: box('Strap','iron',p(x+o,.62,z),(.073,1.24,1.48))
    for x in range(-8,5,2):
        ring('Porthole','bronze',p(x,2.38,2.43),.21,.035,'z',20)
        beam('Porthole','glass',p(x,2.38,2.38),p(x,2.38,2.437),.19,20)
    badge('StripeShip','S E D E F',p(2,2.74,2.50),0,.34)
    # Capstan, broken cargo rails, hawse and an anchor half buried in the silt.
    for x in [-9,-8.1]:
        post('Capstan','rust',x,-2,b+3,b+3.56,.21)
        post('Capstan','iron',x,-2,b+3.56,b+3.67,.29)
    for x in [-3,-2,-1,0,1,3,4,5]:
        post('Rail','rust',x,-.58,b+3.02,b+3.79,.035)
    for a,c in [(-3,1),(3,5)]:
        beam('Rail','rust',p(a,3.8,2.42),p(c,3.8,2.42),.045)
    ring('Hawse','iron',p(6,2.38,2.22),.28,.066,'z')
    beam('Anchor','iron',p(4,.24,6.1),p(6,.18,4.6),.133)
    beam('Anchor','iron',p(3.3,.24,5.35),p(4.7,.24,6.85),.12)
    for s in [-1,1]:
        beam('Fluke','rust',p(4+.7*s,.24,6.1+.75*s),p(4+.7*s+.5,.63,6.1+.75*s-.34),.22,6,.041)
    for i in range(17):
        u=i/16
        ring('Chain','iron',p(6,.25+2.03*u*u,4.6-2.3*u),.115,.029,'x' if i%2 else 'y',10)
    target('Borda sensörü',0,b+1.41,-.74)
    target('Köprüüstü',-6.6,b+3.63,-1.04)
    target('Pruva bağlantısı',7.8,b+2.78,-1.1)

def poyraz():
    for i,(x,z) in enumerate([(0,-2),(-11,-14),(12,-17)]):
        post('Pile','iron',x,z,bed-.15,bed+1.1,2.26,40)
        post('Tower','lemon',x,z,bed+.8,3,1.51,40)
        post('Tower','white',x,z,3,26,1.52,40,.69)
        box('Nacelle','white',(x,26,z),(2.2,2.4,4.9))
        beam('Hub','steel',(x,26,z+2),(x,26,z+3.4),.8)
        for a in [0,tau/3,2*tau/3]:
            pts=[(x+u*cos(a)-v*sin(a),26+v*cos(a)+u*sin(a),z+2.71) for u,v in [(0,0),(1.2,3),(.16,16),(-.3,16),(-.65,3)]]
            poly('Blade','white',pts,(0,0,.22))
        for h in [bed+1.28,-4,-1,.92]:
            ring('Clamp','iron',(x,h,z),1.54,.079)
        post('Platform','lemon',x,z,1.1,1.4,2.96,40)
        ring('Rail','lemon',(x,2.38,z),2.86,.046)
        for j in range(16):
            a=tau*j/16
            post('Rail','iron',x+2.86*cos(a),z+2.86*sin(a),1.4,2.38,.04,8)
        for s in [-1,1]:
            post('Ladder','lemon',x+s*.34,z+1.83,-1.94,2.17,.045,10)
            for y in [bed+2.6,bed+4.8,-6,-3]:
                beam('Sleeve','bronze',(x+s*.58,y,z+1.53),(x+s*.58,y+.19,z+1.53),.185)
            path('Riser','black',[(x+s*.58,-2,z+1.53),(x+s*.58,bed+2.3,z+1.53),
                (x+s*2.37,bed+.28,z+2),(x+s*6,bed+.28,z+2),(x+s*13,bed+.28,z-1)],.146)
        for j in range(12):
            beam('Rung','steel',(x-.34,-1.91+j*.34,z+1.83),(x+.34,-1.91+j*.34,z+1.83),.033)
        target(['Ana kazık','Batı türbini','Doğu türbini'][i],x,bed+3+i,z+1.51)

def ag_koyu():
    for i,(x,z) in enumerate([(0,-4),(-11,-12),(11,-12)]):
        for r in (4,4.55):
            ring('Float','teal',(x,0,z),r,.17)
        for j in range(48):
            a=tau*j/48; u,v=cos(a),sin(a)
            if not j%3:
                beam('Bridge','orange',(x+u*3.88,.08,z+v*3.88),(x+u*4.66,.08,z+v*4.66),.09)
            if not j%6:
                path('Line','lemon',[(x+u*4,0,z+v*4),(x+u*3.6,-5,z+v*3.6),(x+u*5.8,bed,z+v*5.8)],.04)
                box('Anchor','concrete',(x+u*5.8,bed+.26,z+v*5.8),(.94,.62,.94))
            for k in (-1,1):
                b=a+k*.47
                beam('MeshNet','teal',(x+u*4,0,z+v*4),(x+3.6*cos(b),-5,z+3.6*sin(b)),.017,5)
        ring('Float','iron',(x,-5,z),3.6,.1)
        for j in range(16):
            a=j*tau/16
            beam('MeshNet','teal',(x+3.6*cos(a),-5,z+3.6*sin(a)),(x,-5.6,z),.019,5)
        for j in range(32):
            a=j*2.4; r=rng.uniform(.9,2.65); y=rng.uniform(-4.4,-.66)
            p=V((x+r*cos(a),y,z+r*sin(a)))
            d=V((-sin(a),.08,cos(a)))
            beam('StripeShoal','steel',p-d*.17,p+d*.17,.073,8,.015)
            beam('StripeShoal','blue',p-d*.17,p-d*.25,.028,8,.09)
        target(['Merkez ağ','Batı ağı','Doğu ağı'][i],x,-4.97,z+3.66)

def mermer():
    for h in range(4):
        box('Steps','chalk',(0,bed+.17*h,-6),(17-h*.6,.27,14-h*.6))
    b=bed+.62
    for row,z in enumerate([-1,-6,-11]):
        for x in [-6,-2,2,6]:
            h=3.58 if abs(x)==2 or row==1 else 1.38+rng.random()*2
            box('Plinth','granite',(x,b+.22,z),(1.38,.44,1.38))
            post('Base','chalk',x,z,b+.43,b+.65,.66)
            for j in range(4):
                post('Drum','chalk',x,z,b+.65+j*h/4,b+.646+(j+1)*h/4,.492-.02*j,16,.474-.02*j)
            post('Capital','granite',x,z,b+h+.64,b+h+.81,.51,16,.72)
            box('Abacus','chalk',(x,b+h+.9,z),(1.45,.19,1.34))
        for j in range(17):
            a=pi*j/17
            pts=[(r*cos(t),b+4.57+r*sin(t),z-.45) for r,t in [(1.57,a),(2.39,a),(2.39,a+.182),(1.57,a+.182)]]
            poly('Arch','chalk' if j%4 else 'granite',pts,(0,0,.91))
    # Small amphora groups beside the ceremonial aisle.
    for i in range(18):
        x=rng.choice([-1,1])*rng.uniform(3.38,4.98)
        z=rng.uniform(-10.7,-.18)
        post('Jar','rust',x,z,b-.07,b+.37,.13,16,.245)
        post('Jar','rust',x,z,b+.37,b+.55,.245,16,.084)
        post('Jar','bronze',x,z,b+.55,b+.71,.084,16,.11)
        for s in [-1,1]:
            ring('Handle','rust',(x+s*.156,b+.526,z),.083,.021,'z',12)
    for j in range(24):
        x=rng.choice([-1,1])*rng.uniform(9.5,14); z=rng.uniform(-14,3)
        beam('Rubble','chalk',(x,bed+.43,z),(x+1,bed+.4,z-1.1),.49,16)
    for i,(x,z) in enumerate([(-2,-1),(2,-6),(-2,-11)]):
        target(['Giriş sütunu','Orta kaide','İç kemer'][i],x,b+2+i*.6,z+.47)

def bazalt():
    for side in [-1,1]:
        for j in range(18):
            z=5-j*1.8
            for n in range(6):
                x=side*(5.2+1.66*n+sin(j*.68)*1.6)
                h=1+rng.random()*3+n*1.62+sin(j*1.23)*1.2
                post('Prism',rng.choice(['basalt','slate','granite']),x,z+.32*(n%2),bed-.23,bed+h,1,6,.98)
                if rng.random()<.36:
                    post('Vein','glow',x,z+.32*(n%2),bed+h-.11,bed+h-.07,1,6)
    for i,(x,z) in enumerate([(0,-1),(-1,-10),(1,-21)]):
        h=bed+2.8+i*.78
        for a in (0,tau/3,tau*2/3):
            u,v=cos(a),sin(a)
            beam('Leg','orange',(x+1.38*u,bed,z+1.38*v),(x+.3*u,h,z+.3*v),.082)
            post('Foot','steel',x+1.38*u,z+1.38*v,bed,bed+.22,.29)
        post('Sensor','steel',x,z,h-.59,h+.64,.53)
        for y in (h-.52,h+.42):
            post('Beacon','glow',x,z,y,y+.08,.58)
        post('Mast','iron',x,z,h+.64,h+2.14,.066)
        ring('Sensor','orange',(x,h+1.67,z),.53,.045,'z')
        target(['Isı ölçer','Akıntı kaydı','Sismometre'][i],x,h,z+.53)
        lamps.append([x,h+2,z-1])

def sogut():
    for j,x in enumerate([0,-9,9,-18,18]):
        box('Footing','concrete',(x,bed+.55,-2),(3.42,1.27,5.6))
        for s in [-1,1]:
            z=-2+1.79*s
            post('Pier','concrete',x,z,bed+.69,2.3,.89,16)
            for y in [bed+1.44,-1.33,.4]:
                post('Collar','rust',x,z,y,y+.21,.94)
        box('Cap','concrete',(x,2.5,-2),(3.8,.54,6.2))
        if j<3:
            for s in [-1,1]:
                post('Scale','white',x+s*.52,.535,bed+1.4,-.42,.04,8)
                for n in range(9):
                    post('Mark','red',x+s*.52,.535,bed+1.47+n*.53,bed+1.73+n*.53,.045,8)
        if j<3: target(['Merkez ayağı','Batı mesnedi','Doğu mesnedi'][j],x,bed+2.2+.6*j,.68)
    box('Road','iron',(0,3.1,-2),(63,.74,6.4))
    for z in [-4.8,.8]:
        for j in range(-21,21):
            beam('Rail','rust',(j*1.5,3.36,z),(j*1.5,4.4,z),.054)
        beam('Rail','rust',(-31.5,4.39,z),(31.5,4.39,z),.064)
    for i in range(57):
        x=rng.choice([-1,1])*rng.uniform(2.8,23); z=rng.uniform(-23,10)
        y=floor(x,z)+.14
        p=V((x,y,z)); d=V((rng.uniform(-1.4,1.4),.1,-rng.uniform(2,5)))
        beam('Wood','timber',p,p+d,.19,9,.09)
        for k in range(3):
            q=p+d*(.23+.28*k)
            beam('Branch','timber',q,q+V((rng.uniform(-.9,.9),rng.random(),-.54)),.076,7,.02)

def build_landmark(i,x,z):
    # Each station is approached from positive Z. Keep the last four metres
    # in front of the instrument clear, including for a vehicle with an arm.
    y=floor(x,z)
    pair=min(i,5-i)
    if uid=='fener_burnu':
        # Dry stone harbour wall with a submerged breach, ladders and beacons.
        for j in range(-7,8):
            if abs(j)<2 and pair==1: continue
            u=x+j*2.1
            for k in range(3+pair):
                box('Breakwater',rng.choice(['granite','concrete','chalk']),
                    (u+.22*(k%2),floor(u,z)+k*.85+.22,z),(2.06,.84,2.8))
        for a in [-5,5]:
            post('SeaMark','iron',x+a,z,y-1,.65,.37)
            for k in range(3):
                post('SeaMark','red' if i<3 else 'teal',x+a,z,-3.8+k*1.5,-3.1+k*1.5,.41)
            post('Beacon','glow',x+a,z,-1.35,-1.1,.43)
        if pair==1:
            beam('Lintel','rust',(x-6,y+4,z),(x+6,y+4,z),.32)
        if pair==2:
            for a in [-7,7]:
                for b in [-9,-5,-1]:
                    post('Wharf','timber',x+a,z+b,floor(x+a,z+b)-.8,1,.36)
            box('Jetty','timber',(x,.94,z-5),(16,.48,10))
    elif uid=='sedef_batigi':
        # Wreck field: grounded cargo, skeletal frames and collapsed loading gear.
        if pair==0:
            for a in [-8,-2,5]:
                for b in [-5,0]:
                    v=floor(x+a,z+b)
                    box('Cargo','rust' if a<0 else 'enamel',(x+a,v+1,z+b),(5.8,2.4,2.5))
                    for k in range(-8,9):
                        box('CargoRib','iron',(x+a+k*.31,v+1,z+b+1.26),(.086,2.32,.08))
        elif pair==1:
            box('Keel','iron',(x,y-.1,z),(23,.7,1.15))
            for a in range(-10,11,2):
                for side in [-1,1]:
                    path('Rib','rust',[(x+a,y,z),(x+a,y+.9,z+side*2.55),(x+a,y+3.85+rng.random(),z+side*3.62)],.18)
            for side in [-1,1]:
                beam('Brace','timber',(x-10,y+2,z+side*3),(x+10,y+2,z+side*3),.14)
        else:
            for a in [-6,-2,2]:
                post('Winch','iron',x+a,z,floor(x+a,z)-.9,y+2.3,1.52)
                ring('Winch','bronze',(x+a,y+2.25,z),1.3,.17,steps=20)
            for b in [-1.55,1.55]:
                beam('Derrick','rust',(x-6,y+1,z+b),(x+7,y+9,z+b),.19)
                beam('Derrick','iron',(x-4,y+1,z+b),(x+7,y+9,z+b),.1)
            beam('Derrick','iron',(x+7,y+9,z-1.55),(x+7,y+9,z+1.55),.3)
            beam('Wire','steel',(x+7,y+9,z),(x+7,y+3.5,z),.054)
            ring('Hook','bronze',(x+7,y+3,z),.48,.12,'z',18)
    elif uid=='poyraz':
        # Open steel jacket: the cross bracing leaves a swim-through down the middle.
        for a in [-4,4]:
            for b in [-4,4]:
                post('Jacket','lemon',x+a,z+b,floor(x+a,z+b)-.75,2,.52)
                for k in range(3):
                    h=y+1.8+k*5.2
                    post('Flange','iron',x+a,z+b,h,h+.3,.64)
                    beam('Truss','orange',(x+a,h,z+b),(x-a,h+5.2,z+b),.16)
                    beam('Truss','orange',(x+a,h,z+b),(x+a,h+5.2,z-b),.16)
        box('Deck','iron',(x,1.1,z),(11,.68,11))
        box('Transformer','white',(x,3.4,z),(7,4,8))
        for a in [-2,2]:
            for k in range(5):
                box('Switch','orange',(x+a,y+1+k*.62,z+3.7),(1.4,.48,.67))
        for a in [-1.34,1.34]:
            path('Feeder','black',[(x+a,y+1,z+3.7),(x+a,y+1,z),(x+a,-1,z)],.2)
    elif uid=='ag_koyu':
        # Square floating pens with suspended weights, permeable mesh and a fish shoal.
        side=4.8+pair
        for a in [-side,side]:
            for b in [-side,side]:
                post('Float','orange',x+a,z+b,-.74,.5,.47)
                post('Suspension','iron',x+a,z+b,floor(x+a,z+b),0,.06)
                box('Sinker','concrete',(x+a,floor(x+a,z+b)+.18,z+b),(1.4,.8,1.4))
        for d in range(4):
            def wall(u,v):
                a=d*pi*.5
                return (x+u*cos(a)-side*sin(a),v,z+u*sin(a)+side*cos(a))
            for h in [0,-5.6]:
                beam('Cage','teal',wall(-side,h),wall(side,h),.165)
            for k in range(-9,10):
                u=side*k/10
                for direction in [-1,1]:
                    beam('Net','teal',wall(u,0),wall(u+direction*.47,-5.6),.021,5)
        for k in range(45):
            p=V((x+rng.uniform(-3,3),rng.uniform(-5,-1),z+rng.uniform(-3,3)))
            d=V((.22,.02,.09))
            beam('StripeShoal','steel',p-d,p+d,.1,7,.02)
            beam('StripeShoal','blue',p+d,p+d*1.6,.032,6,.12)
    elif uid=='mermer_gecidi':
        # Travertine galleries. Wedge-shaped voussoirs around each arch opening.
        for dz in range(-pair*5-5,1,5):
            for a in [-8,-4,0,4,8]:
                post('Gallery','chalk',x+a,z+dz,floor(x+a,z+dz)-1,y+3.7,.46,12)
                box('Capital','granite',(x+a,y+3.66,z+dz),(1.23,.41,1.31))
            for a in [-6,-2,2,6]:
                for k in range(11):
                    ang=k*pi/11
                    pts=[(x+a+r*cos(t),y+3.8+r*sin(t),z+dz-.44) for r,t in
                         [(1.58,ang),(2.22,ang),(2.22,ang+.28),(1.58,ang+.28)]]
                    poly('Vault','chalk' if k!=5 else 'bronze',pts,(0,0,.88))
    elif uid=='bazalt':
        # A pair of chimney ridges and a research habitat over the central fault.
        for side in [-1,1]:
            for j in range(24):
                a=side*rng.uniform(3.5,11)
                b=rng.uniform(-12,4)
                h=y+2+abs(a)*rng.uniform(.48,1.5)
                post('Flue',rng.choice(['slate','basalt']),x+a,z+b,floor(x+a,z+b)-.6,h,1,6,.78)
                post('Vein','glow',x+a,z+b,h-.19,h-.10,.8,6)
            post('Mast','orange',x+side*2.2,z,y-2,y+5,.12)
        if pair==2:
            beam('Habitat','steel',(x,y+5,z),(x,y+5,z-9),1.9,24)
            ring('Hatch','orange',(x,y+5,z+.04),1.3,.12,'z')
        else:
            for j in range(3):
                ring('Seismograph','orange',(x,y+2+j*.42,z),2.24,.1,steps=24)
    else:
        # Timber landing, fallen road spans, and a second bridge with a steel truss.
        for a in range(-12,13,6):
            for b in [-2,2]:
                u=x+a
                h=1.4 if pair!=1 else y+3+a*.15
                post('RiverPile','timber' if pair==0 else 'concrete',u,z+b,floor(u,z+b)-1,h,.45)
                post('Clamp','rust',u,z+b,h-1,h-.82,.52)
                if a<12:
                    beam('Truss','rust',(u,h,z+b),(u+6,h+(.9 if pair==1 else 0),z+b),.26)
                    if pair==2:
                        beam('Truss','iron',(u,h,z+b),(u+6,h-3,z+b),.125)
                        beam('Truss','iron',(u,h-3,z+b),(u+6,h,z+b),.125)
            if pair==0:
                for k in range(5):
                    box('Slip','timber',(u+k*1.16,h,z),(1.12,.18,5.1))
        if pair==2: box('Deck','concrete',(x,1.5,z),(26,.36,5.8))
        if pair==1:
            for a in [-10,-4,4,9]:
                beam('Debris','concrete',(x+a,y-.2,z+2),(x+a+3,y+3,z-2),1,6)

def build_outer_survey():
    global bays
    bays=[]
    for i,((x,z),name) in enumerate(zip(stops,labels)):
        build_landmark(i,x,z)
        # Survey plate faces an unobstructed south approach. Two retrieval bays
        # hold real, removable instruments spawned by the game.
        z+=8
        y=floor(x,z)
        post('Gauge','iron',x,z,y-.54,y+3.5,.168)
        post('Beacon','glow',x,z,y+3.5,y+3.83,.185)
        box('Gauge','concrete',(x,y+.08,z),(1.6,.43,1.16))
        target(name,x,y+2.5,z+.23)
        if i in (0,4):
            bx=x+1.8
            by=floor(bx,z)
            box('SampleBay','iron',(bx,by+.64,z),(1.32,.09,.84))
            for a in (-.58,.58):
                post('SampleBay','orange',bx+a,z,by-.9,by+1.4,.054)
            beam('SampleBay','orange',(bx-.58,by+1.4,z),(bx+.58,by+1.4,z),.054)
            bays.append(dict(label=name+' • Kayıt kutusu',pos=[bx,by+.77,z+.07]))
    # Survey routes: weighted yellow markers paired with cyan lights. Keep a
    # low profile along the track to avoid invisible collision lines.
    for (x,z),(xx,zz) in list(zip(stops,stops[1:]+stops[:1]))+[((0,-6),p) for p in stops]:
        distance=sqrt((xx-x)**2+(zz-z)**2)
        count=int(distance/6)
        for j in range(1,count):
            u=x+(xx-x)*j/count; v=z+(zz-z)*j/count+8
            if max(abs(u),abs(v+6))<24 or any((u-a)**2+(v-b)**2<15**2 for a,b in stops): continue
            y=floor(u,v)
            post('Route','lemon',u,v,y-.3,y+.72,.083,8)
            post('Beacon','glow',u,v,y+.72,y+.86,.096,8)
    # Patchy outcrops and sea fans, with bare sand lanes between colonies.
    for k in range(215):
        u=rng.uniform(-113,113); v=rng.uniform(-128,68)
        if max(abs(u),abs(v+6))<32 or any((u-a)**2+(v-b)**2<23**2 for a,b in stops): continue
        c=rng.choice(['granite','slate','basalt'] if uid!='mermer_gecidi' else ['chalk','granite'])
        for j in range(8):
            x=u+rng.uniform(-6,6); z=v+rng.uniform(-6,6)
            r=rng.uniform(.55,3.8) if j<3 else rng.uniform(.18,.95)
            rock(x,floor(x,z)-.07*r,z,r,r*rng.uniform(.56,1.66),c)
        for j in range(15):
            x=u+rng.uniform(-8,8); z=v+rng.uniform(-8,8)
            col=rng.choice(['coral','reef','bronze'] if uid=='bazalt' else ['weed','moss','coral'])
            p=V((x,floor(x,z)-.13,z))
            for a in (0,1.6,3.2,4.8):
                h=rng.uniform(.48,1.42)
                off=V((.29*cos(a),0,.29*sin(a)))
                side=V((-.078*sin(a),0,.078*cos(a)))
                mid=p+off+V((0,.55*h,0))
                geo('StripeKelp',col,[p-side,p+side,mid+side,mid-side,mid+V((.12,.45*h,.07))],[(0,1,2,3),(3,2,4)])
    # Delivery tray at the launch mat. A third unit offers practice near spawn.
    box('Tray','teal',(1.36,bed+.21,8),(1.44,.12,1.2))
    for a in [-.68,.68]:
        box('Tray','lemon',(1.36+a,bed+.32,8),(.06,.18,1.2))
    box('Tray','glow',(1.36,bed+.29,7.46),(1.32,.04,.071))
    box('Practice','iron',(-1.45,bed+.44,5.52),(.96,.92,.85))
    bays.insert(0,dict(label='Deneme kutusu',pos=[-1.45,bed+.985,5.55]))

sites={'fener_burnu':(8,'sand',fener,4.4),'sedef_batigi':(14,'sand',sedef,2.9),
    'poyraz':(17,'sand',poyraz,3.8),'ag_koyu':(10,'sand',ag_koyu,5.7),
    'mermer_gecidi':(9,'sand',mermer,3.8),'bazalt':(28,'slate',bazalt,3.6),
    'sogut_koprusu':(7,'mud',sogut,2.8)}
mf=ROOT/'data/kesif_sites.json'
manifest=json.loads(mf.read_text('utf-8')) if mf.exists() else {}
for key,(depth,surface,draw,lift) in (sites.items() if __name__=="__main__" else ()):
    if selected and key not in selected: continue
    start(key)
    bed=-depth; targets={}; lamps=[]
    drop,phase,stops,labels=routes[key]
    terrain(surface); draw()
    build_outer_survey()
    finish()
    manifest[key]=dict(glb='env_'+key+'.glb',bed=bed,channel_phase=phase,drop=drop,bounds_m=dict(x=[X0,X1],y=[bed-drop-2,6],z=[Z0,Z1]),
        spawn_rov=[0,bed+lift,7],tether_anchor=[0,-.45,10],dock_zone=dict(pos=[0,bed+lift,8],radius_m=3.6),
        inspection_targets=targets,lamp_positions=lamps,sample_bays=bays)
if manifest and __name__=="__main__": mf.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
