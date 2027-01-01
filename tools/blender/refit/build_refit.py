"""ROVLab service revision. Blender 5.3, local +Y up, nose -Z, metres.
Import the shipping mesh into a reference collection. Export only the authored layer.
Use -- followed by any subset of the nine keys for incremental builds.
"""
from pathlib import Path
import sys,json
from math import sin,cos,pi,tau,radians,atan
import bpy
from mathutils import Matrix, Vector as V

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'kesif'))
import build as g
from build import box,beam,poly,post,ring,geo,badge,mat
OUT=HERE/'kaynak'
ASSETS=g.GLB/'refit'
for folder in [OUT,ASSETS]: folder.mkdir(exist_ok=True,parents=True)
manifest=json.loads((g.ROOT/'data/environments_manifest.json').read_text('utf8'))
g.palette.update(mint='77ffe9',amber='ffad32',violet='ef65ff',pearl='e7f5ef',ink='112433',jade='14d1ba')
def b(v):
    x,y,z=v
    return V((x,-z,y))
def group(name,p=(0,0,0),yaw=0,pitch=0,roll=0):
    flush()
    root=bpy.data.objects.new(name,None)
    bpy.context.collection.objects.link(root)
    root.empty_display_size=.013 if vehicle else .24
    root.location=b(p)
    root.rotation_euler=(Matrix.Rotation(yaw,3,'Z') @ Matrix.Rotation(pitch,3,'X') @ Matrix.Rotation(-roll,3,'Y')).to_euler()
    g.base=root
    return root
def flush():
    if g.bins: g.assemble(vehicle)
    g.base=None

def plaque(name,w,h,depth,colour='navy',lip='steel'):
    # Chamfered bezel, inset printed face and four captive bolts.
    for layer,(m,k,z) in enumerate([(lip,1.,-depth*.44),(colour,.927,depth*.26)]):
        a=w*.5*k; d=h*.5*k; c=min(a,d)*.22
        shape=[(-a+c,-d),(a-c,-d),(a,-d+c),(a,d-c),(a-c,d),(-a+c,d),(-a,d-c),(-a,-d+c)]
        poly(name+str(layer),m,[(x,y,z) for x,y in shape],(0,0,depth*(.76 if layer==0 else .35)))
    for s in (-1,1):
        for t in (-1,1):
            beam(name+'Rivet','steel',(s*w*.407,t*h*.32,depth*.57),(s*w*.407,t*h*.32,depth*.73),min(w,h)*.037,8)
def chevron(x,y,z,s,c,sign=1):
    poly('Chevron',c,[(x+sign*i*s,y+j*s,z) for i,j in [(-.51,-.55),(-.04,-.55),(.52,0),(-.04,.55),(-.51,.55),(.02,0)]],(0,0,.023*s))

def kobra():
    for sx,side in [(-1,'L'),(1,'R')]:
        for sz,end,num in [(-1,'F','01'),(1,'A','02')]:
            slope=.010*.065/.066 if sz<0 else .006
            y=(.139 if sz<0 else .14)-slope*(.123-.06)/.15
            group('Service_'+end+side,(sx*.09,y+.00058,sz*.123),0,-pi/2+sz*atan(slope/.15))
            plaque('Plate',.043,.019,.00165,'navy','steel')
            badge('Serial',side+' '+num,(.002,0,.0011),0,.0112,'pearl')
            box('PortCode','orange' if sx<0 else 'teal',(-.014,0,.00112),(.0032,.012,.00012))
    # Use the textured safety bands only on the fixed side runners.
    for s in (-1,1):
        group('K6_RubRail',(.169*s,-.116,0),s*pi/2)
        plaque('Runner',.267,.025,.004,'navy','iron')
        for i in range(5):
            chevron((.062+i*.013)*s,0,.0025,.012,'orange' if s<0 else 'teal',s)
        badge('FleetCode','K O B R A   /   6',(0,0,.0026),0,.016,'pearl')
        box('RunnerPaint','white',(-.077*s,0,.0026),(.056,.004,.00032))

def anakonda():
    for s in (-1,1):
        group('TrimGauge',(.2012*s,-.117,.083),s*pi/2)
        plaque('Gauge',.174,.031,.003,'navy','iron')
        for j in range(-7,8):
            d=.010 if j%2==0 else .005
            box('Tick','lemon' if j==0 else 'pearl',(-s*j*.01,-.011+d/2,.002),(.0013,d,.00027))
        for dz in [-60,-30,0,30,60]:
            badge('Mark',str(dz),(-s*dz/1000,.006,.0023),0,.008,'lemon' if dz==0 else 'pearl')
        group('ArmStop',(.201*s,-.117,-.115),s*pi/2)
        plaque('Stop',.122,.03,.003,'lemon','iron')
        for j in range(5):
            chevron(s*(.006+j*.01),0,.002,.012,'ink',s)
        badge('Limit','ARM',(-.026*s,0,.0021),0,.015,'ink')
        group('FrontStop',(.102*s,-.121,-.215),pi)
        box('CrossbarBand','lemon',(0,0,0),(.125,.018,.004))
        for j in range(-3,4):
            poly('Slash','black',[(j*.016+i,k,.0022) for i,k in [(-.008,-.009),(-.001,-.009),(.008,.009),(.001,.009)]],(0,0,.0004))
        box('StopEdge','orange',(s*.06,0,.0024),(.005,.019,.0005))

def engin():
    group('Reflectors')
    for z,paint,n in [(-.258,'mint',1),(-.052,'teal',1),(.052,'orange',2),(.255,'amber',2)]:
        for k in range(n):
            z0=z+(k-(n-1)*.5)*.009
            for j in range(16):
                # Each patch follows the forward or aft clamp cylinder.
                a=tau*j/16
                pts=[(.11325*cos(t),.11325*sin(t),z0-.0029) for t in [a+.012+i*.09 for i in range(5)]]
                poly('RetroTape',paint,pts+[(x*.991,y*.991,u) for x,y,u in reversed(pts)],(0,0,.0058))
    for s in (-1,1):
        group('HullDirection',(.1055*s,.011,0),s*pi/2)
        plaque('Compass',.081,.016,.003,'navy','iron')
        for j in [-1,0,1]:
            chevron(j*.015,0,.0019,.011,'mint',s)
    group('NoseRing')
    ring('Bumper','teal',(0,0,-.361),.076,.0021,'z',48)
    ring('RearBand','orange',(0,0,.401),.060,.0021,'z',40)

def golyat():
    group('Fairlead',(0,.104,.34))
    for s in [-1,1]:
        # Cable stays on the existing gantry, between the two chamfered guide shoes.
        x=.048*s
        box('PanelFoot','iron',(x,-.004,-.009),(.029,.023,.039))
        post('GuidePin','steel',x,-.009,.002,.046,.0065,16)
        for y,c in [(.006,'lemon'),(.016,'navy'),(.026,'lemon')]:
            post('Roller',c,x,-.009,y,y+.01,.0105,18)
        post('GuideCap','steel',x,-.009,.037,.043,.011,16)
        box('RailMark','navy',(s*.153,-.015,.011),(.181,.024,.025))
        box('RailFace','navy',(s*.153,-.002,.018),(.182,.004,.016))
        for i in range(5):
            group('GuideArrow',(s*(.084+.033*i),.1042,.358),0,-pi/2)
            chevron(0,0,.00025,.017,'lemon' if i%2==0 else 'pearl',-s)
        group('GuidePlate',(.153*s,.087,.364))
        plaque('Fairlead',.181,.026,.004,'navy','steel')
        badge('CableSide','S T B D' if s>0 else 'P O R T',(s*.026,0,.0027),0,.016,'mint' if s>0 else 'amber')
        for j in range(3): chevron(-s*(.018+j*.019),0,.0026,.014,'lemon',-s)
        group('GantryMarks'+str(s),(0,.104,.34))
    ring('Gland','lemon',(0,0,.018),.0158,.0019,'z',24)

def mantis():
    shell=bpy.data.objects['Shell_UpperGreen']
    inv=shell.matrix_world.inverted()
    # Sample a close-fitting socket from the actual shell, leaving a flat 116 x 130 mm pad seat.
    group('MantisSeat')
    nx,nz=24,28
    verts=[]; faces=[]
    for i in range(nx+1):
        x=(2*i/nx-1)*.058
        for j in range(nz+1):
            z=(2*j/nz-1)*(.065-max(0,abs(x)-.046)*.8)
            ok,pt,normal,idx=shell.ray_cast(inv@b((x,.3,z)),inv.to_3x3()@b((0,-1,0)))
            if not ok: raise RuntimeError('Missing seat contact')
            verts.append((x,(shell.matrix_world@pt).z-.0006,z))
            verts.append((x,.0935,z))
            k=len(verts)-2
            d=2*(nz+1)
            if i and j: faces.extend([(k,k-2,k-d-2,k-d),(k+1,k-d+1,k-d-1,k-1)])
            if i and j in (0,nz): faces.append((k,k-d,k-d+1,k+1))
            if j and i in (0,nx): faces.append((k,k-2,k-1,k+1))
    geo('ConformalBase','iron',verts,faces)
    for s in [-1,1]:
        box('SeatRim','teal',(s*.058,.09,0),(.002,.005,.108))
        for z in [-.04,0,.04]:
            beam('SeatBolt','steel',(.057*s,.082,z),(.059*s,.082,z),.0021,8)
    group('OpticGuard')
    ring('Seal','teal',(0,.004,-.0835),.057,.00165,'z',44)
    for i in range(12):
        a=tau*i/12
        beam('WitnessMark','lemon' if i%3==0 else 'pearl',(.055*cos(a),.004+.055*sin(a),-.0864),
             (.059*cos(a),.004+.059*sin(a),-.0864),.00095,6)

MODELS={'bluerov2_std':('kobra6_mitras_std',kobra),'bluerov2_heavy':('anakonda8_mitras',anakonda),
        'torpedo_hybrid':('enginx_mitras',engin),'goliath_catamaran':('golyat8_utras',golyat),
        'micro_observer':('mantis4_m100',mantis)}
def produce(key,src,draw):
    global vehicle
    vehicle=key in MODELS
    g.start(key,vehicle)
    path=g.GLB/('rovs' if vehicle else 'environments')/(src+'.glb')
    bpy.ops.import_scene.gltf(filepath=str(path))
    bpy.ops.object.select_all(action='DESELECT')
    original=set(bpy.data.objects)
    bpy.context.view_layer.update()
    if vehicle:
        for m in bpy.data.materials:
            colour=next((v for k,v in [('Crimson','red'),('Green','moss'),('Steel','steel'),('Silver','steel'),
                ('Rubber','rubber'),('Foam','slate'),('Carbon','black'),('Lens','glass'),('Acrylic','glass'),
                ('Red','red'),('Titanium','steel'),('Black','black')] if k in m.name),'iron')
            m.diffuse_color=tuple((g.np.array(list(bytes.fromhex(g.palette[colour])))/255)**2.2)+(1,)
            if m.use_nodes:
                shader=m.node_tree.nodes.get('Principled BSDF')
                if shader: shader.inputs['Base Color'].default_value=m.diffuse_color
    draw()
    flush()
    for c,m in g.mats.items():
        m.name='Rev_'+c
        shader=m.node_tree.nodes.get('Principled BSDF')
        if c in ('mint','amber','violet','pearl','jade'):
            shader.inputs['Emission Color'].default_value=m.diffuse_color
            shader.inputs['Emission Strength'].default_value=.77 if c!='pearl' else .13
        shader.inputs['Roughness'].default_value=.52 if vehicle else .85
    coll=bpy.data.collections.new('02 | Servis')
    bpy.context.scene.collection.children.link(coll)
    for ob in set(bpy.data.objects)-original:
        for col in list(ob.users_collection): col.objects.unlink(ob)
        coll.objects.link(ob)
        ob.select_set(True)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                space=area.spaces.active
                space.shading.color_type='MATERIAL'
                space.region_3d.view_distance=1.18 if vehicle else (12 if key!='abisal_cukur' else 15)
                if not vehicle:
                    space.region_3d.view_location=b({'baslangic':(6,-3.5,-8),'baraj_dalisi':(0,-14.5,-32),
                         'havuz':(-12,-2.88,9),'abisal_cukur':(4,-102,5)}[key])
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(key+'.blend')),compress=True)
    bpy.ops.export_scene.gltf(filepath=str(ASSETS/(key+'.glb')),export_format='GLB',
        use_selection=True,export_apply=True,export_yup=True,export_animations=False,
        export_lights=False,export_cameras=False)
    print('READY',key,len(set(bpy.data.objects)-original),flush=True)

for key,(src,draw) in MODELS.items():
    if not g.selected or key in g.selected: produce(key,src,draw)

def arena():
    for j,(p,deg) in enumerate(zip(manifest['baslangic']['waypoints'],[-20,-35,-25,10,35,40,20,0])):
        x,y,z=p
        a=radians(deg)
        group('Gate_%02d'%(j+1),(x,y+1.59,z),a)
        plaque('GatePlate',1.02,.47,.057,'navy','orange')
        badge('GateNumber','%02d'%(j+1),(-.17,0,.036),0,.347,'pearl')
        if j<7:
            for dx in [.125,.272]: chevron(dx,0,.036,.166,'mint',1 if j<4 else -1)
        else:
            for u in range(4):
                for v in range(4):
                    box('Finish','pearl' if (u+v)%2==0 else 'ink',(.092+u*.069,-.103+v*.069,.037),(.069,.069,.004))
        badge('GateBack','%02d'%(j+1),(0,0,-.027),pi,.29,'amber')
        for s in (-1,1):
            box('Bracket','iron',(s*.262,-.273,0),(.065,.195,.075))
            for h in range(3):
                a0=pi/2*s+(.48-.48*h)
                path=[(1.285*sin(t),1.285*cos(t)-1.59,0) for t in [a0-.07,a0,a0+.07]]
                g.path('RingWrap','white' if h!=1 else ('teal' if s>0 else 'orange'),path,.121,16)

def pool():
    # Closely follow the existing 8-degree easel. The span between the ends is one metre.
    group('OpticalChart',(-12.2,-2.88,9.142),pi,-radians(8))
    box('Backing','navy',(0,0,0),(1.606,1.124,.018))
    box('Enamel','white',(0,0,.012),(1.55,1.067,.008))
    for i in range(10):
        for j in range(6):
            box('Chess','ink' if (i+j)%2 else 'pearl',(-.45+.1*i,-.212+.1*j,.017),(.1,.1,.002))
    for j in range(51):
        length=.07 if j%5==0 else .035
        box('Metric','ink',(-.5+.02*j,-.337-length/2,.017),(.005,length,.003))
    for x,t in [(-.5,'0'),(0,'0.50'),(.5,'1.00 m')]:
        badge('Units',t,(x,-.453,.019),0,.063,'ink')
    badge('Legend','ROVLAB   /   OPTIC    10 cm',(0,.438,.019),0,.075,'ink')
    for s in [-1,1]:
        for j,c in enumerate(['red','orange','lemon','teal','blue','navy']):
            box('Swatch',c,(s*.634,.287-j*.097,.019),(.112,.089,.004))
        for h in [-1,1]:
            for r in [.028,.052,.074]:
                ring('Focus','ink',(s*.648,h*.404,.02),r,.0046,'z',30)
    for x,y,label,c in [(1.71,-3.8,'3.80 m','teal'),(6.29,-6.5,'6.50 m','orange')]:
        group('Transition_'+c,(x,y+.017,0),-pi/2,-pi/2)
        for i in range(-10,11):
            box('Stripe','navy',(i,0,0),(.986,.45,.012))
            for s in [-1,1]:
                box('Edge',c,(i,s*.195,.009),(.986,.044,.009))
            if i%4==0:
                badge('Depth',label,(i,0,.011),0,.197,'pearl')
            else:
                for h in [-.29,0,.29]:
                    poly('Arrow',c,[(i+h-a,b,.01) for a,b in [(-.103,-.105),(0,.004),(.103,-.105),(.103,.001),(0,.11),(-.103,.001)]],(0,0,.005))
        for z in [-10.91,10.91]:
            group('DepthBoard',(x,-2.12,z),0 if z<0 else pi)
            plaque('WallSign',1.8,.72,.07,'navy',c)
            badge('WallDepth',label,(0,0,.05),0,.345,'pearl')

def dam():
    sections=[('P',[(0,z) for z in [-32,-38,-44,-49.5]],0),
              ('N',[(0,z) for z in [-78,-86,-94]],0),
              ('B',[(18,z) for z in [-56,-48,-40,-33]],0),
              ('E',[(9.5,-67)],pi/2),('W',[(-9.5,-67)],pi/2)]
    for part,points,a in sections:
        for j,(x,z) in enumerate(points):
            label=part+'-%02d'%(j+1)
            group('Joint_'+label,(x,-14.5,z),a)
            # Concentric worn interior seals. Keep the pipe clear at its working diameter.
            for edge in [-.12,.12]:
                ring('Seal','rust',(0,0,edge),1.579,.021,'z',48)
            for k in range(24):
                t=k*tau/24
                beam('Stud','steel',(1.596*cos(t),1.596*sin(t),0),(1.55*cos(t),1.55*sin(t),0),.032,6)
            # Accumulation follows the lower inner curve and fades to broken flecks at the edges.
            for s in [-1,1]:
                for i in range(19):
                    t0=s*(.13+i*.046)
                    t1=t0+s*.049
                    h=g.rng.uniform(.08,.33)*(1-i*.033)
                    pts=[(1.561*sin(t),-1.561*cos(t),v) for t,v in [(t0,-h),(t1,-h*.8),(t1,h),(t0,h*.67)]]
                    poly('Deposit',g.rng.choice(['mud','moss','granite']),pts,(.009*sin(t0),-.009*cos(t0),0))
            for s in [-1,1]:
                n=V((cos(a)*s,0,-sin(a)*s))
                group('Egress_'+label,V((x,-14.5,z))+n*1.52,a-s*pi/2)
                plaque('ExitTag',1.36,.427,.066,'navy','teal')
                badge('JointID',label,(-s*.253,.012,.043),0,.212,'pearl')
                for i in range(2):
                    chevron(s*(.195+i*.194),0,.043,.205,'mint',s)
            group('Return_'+label,(x,-16.018,z),a,-pi/2)
            for k in [-.32,0,.32]:
                poly('ExitPaint','jade',[(u,k+v,.01) for u,v in [(-.33,.11),(0,-.065),(.33,.11),(.33,-.01),(0,-.185),(-.33,-.01)]],(0,0,.009))
    # Local +Z is the egress vector for the two long trunks. East and west lead east to the B outlet.
    for z in [-67,-57]:
        group('Junction',(0,-14.45,z))
        # Architectural threshold lights are physical props, so remain visible with navigation helpers off.
        for s in [-1,1]:
            for j in range(3):
                box('Threshold','jade',(s*(1.04-j*.19),1.1+j*.104,4.97),(.15,.054,.088))

def trench():
    for index,(depth,z,c) in enumerate([(105,5,'mint'),(215,-26,'amber'),(345,-52,'violet')],1):
        for side in [-1,1]:
            group('DepthPost_%d_%s'%(depth,'L' if side<0 else 'R'),(side*5.6,-depth,z))
            post('SolidBase','iron',0,0,-.34,.21,.65,8,.52)
            post('SolidStem','steel',0,0,.2,3.32,.105,16)
            for k in range(4):
                t=tau*k/4
                beam('Tie','iron',(.45*cos(t),.18,.45*sin(t)),(0,1.04,0),.044)
                post('Nut','bronze',.46*cos(t),.46*sin(t),.2,.27,.056,6)
            for h in [.4,.72,1.04]:
                post('Band','orange',0,0,h,h+.118,.122,16)
            for k in range(index):
                post('Signal',c,0,0,2.52+k*.3,2.73+k*.3,.194,16)
            post('Cap','iron',0,0,3.33,3.44,.21,12)
            for d in [1,-1]:
                group('Station_%d'%depth,(side*5.6,1.86-depth,z+.14*d),0 if d>0 else pi)
                plaque('SolidBoard',1.9,.91,.11,'navy',c)
                badge('Depth','%d m'%depth,(0,.055,.072),0,.387,c)
                for k in range(index):
                    box('Bars',c,((k-.5*(index-1))*.235,-.255,.073),(.17,.046,.02))

for id,draw in [('baslangic',arena),('havuz',pool),('baraj_dalisi',dam),('abisal_cukur',trench)]:
    if not g.selected or id in g.selected: produce(id,'env_'+id,draw)
