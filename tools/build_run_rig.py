import bpy, math, random
from mathutils import Vector, Matrix
from math import sin, cos, pi, sqrt
from pathlib import Path
OUT=Path(__file__).resolve().parents[1]/'art'/'rig'; OUT.mkdir(parents=True,exist_ok=True)
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
random.seed(11)
def mat(n,c,metal=0,rough=.7):
 m=bpy.data.materials.new(n); m.diffuse_color=(*c,1); m.use_nodes=True
 p=m.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=(*c,1);p.inputs['Metallic'].default_value=metal;p.inputs['Roughness'].default_value=rough
 return m
steel=mat('Aço envelhecido',(.28,.29,.28),.75,.47); rim=mat('Arestas de aço',(.43,.43,.40),.8,.37)
dark=mat('Cota escura',(.10,.11,.105),.5,.72); leather=mat('Couro gasto',(.15,.092,.052),0,.88); cloth=mat('Tecido castanho',(.16,.135,.095),0,.96)
skin=mat('Pele',(.53,.34,.23),0,.82); hair=mat('Cabelo castanho',(.09,.059,.034)); eye=mat('Olhos',(.085,.069,.055)); brass=mat('Bronze',(.45,.31,.13),.7,.5)
v=lambda x,y,z:Vector((x,y,z))
bones={}
def B(n,h,t,parent=None): bones[n]=(Vector(h),Vector(t),parent)
B('root',(0,0,0),(0,0,.2))
B('pelvis',(0,0,.97),(0,0,1.04),'root')
B('spine',(0,0,1.04),(0,0,1.45),'pelvis')
B('head',(0,0,1.48),(0,0,1.81),'spine')
for side,sgn in [('L',1),('R',-1)]:
 x=sgn*.105
 B('thigh.'+side,(x,0,.97),(x,0,.50),'pelvis')
 B('shin.'+side,(x,0,.50),(x,0,.08),'thigh.'+side)
 B('foot.'+side,(x,0,.08),(x,-.19,.08),'shin.'+side)
 x=sgn*.255
 B('upper.'+side,(x,0,1.435),(x,0,1.14),'spine')
 B('fore.'+side,(x,0,1.14),(x,0,.87),'upper.'+side)
 B('hand.'+side,(x,0,.87),(x,0,.75),'fore.'+side)
arm_data=bpy.data.armatures.new('Esqueleto humano original'); rig=bpy.data.objects.new('Guerreiro_Rig',arm_data);bpy.context.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
for n,(h,t,p) in bones.items():
 b=arm_data.edit_bones.new(n);b.head=h;b.tail=t
 if p: b.parent=arm_data.edit_bones[p]
bpy.ops.object.mode_set(mode='OBJECT')
def bind(o,n,m):
 bpy.context.view_layer.objects.active=o;o.select_set(True)
 bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
 o.data.materials.append(m)
 vg=o.vertex_groups.new(name=n);vg.add(list(range(len(o.data.vertices))),1,'REPLACE')
 mod=o.modifiers.new('Rig humano','ARMATURE');mod.object=rig
 o.parent=rig
 o.select_set(False)
 return o
def ell(n,loc,scale,m,bone,seg=16,rings=12):
 bpy.ops.mesh.primitive_uv_sphere_add(segments=seg,ring_count=rings,location=loc)
 o=bpy.context.object;o.name=n;o.scale=scale
 for f in o.data.polygons:f.use_smooth=True
 return bind(o,bone,m)
def box(n,loc,scale,m,bone,bevel=.018,rot=None):
 bpy.ops.mesh.primitive_cube_add(size=1,location=loc)
 o=bpy.context.object;o.name=n;o.dimensions=scale
 if rot:o.rotation_euler=rot
 bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
 if bevel:
  md=o.modifiers.new('Bordas','BEVEL');md.width=bevel;md.segments=2
  bpy.ops.object.modifier_apply(modifier=md.name)
 return bind(o,bone,m)
def taper(n,p0,p1,r0,r1,m,bone):
 d=Vector(p1)-Vector(p0)
 bpy.ops.mesh.primitive_cone_add(vertices=12,radius1=r0,radius2=r1,depth=d.length,location=(Vector(p0)+Vector(p1))/2)
 o=bpy.context.object;o.name=n;o.rotation_euler=d.to_track_quat('Z','Y').to_euler()
 for f in o.data.polygons:f.use_smooth=True
 return bind(o,bone,m)
# Realistic human proportions with individually articulated armor plates.
ell('Quadril', (0,0,.96),(.19,.12,.13),cloth,'pelvis')
ell('Tórax', (0,0,1.25),(.225,.125,.27),dark,'spine')
ell('Couraça', (0,-.023,1.28),(.211,.132,.23),steel,'spine')
for z in [1.08,1.13,1.18]:
 box('Lâmina abdominal',(0,-.115,z),(.34,.035,.049),steel,'spine',.015)
box('Cinto',(0,0,1.02),(.39,.255,.075),leather,'pelvis',.025)
box('Fivela',(0,-.14,1.02),(.065,.025,.065),brass,'pelvis',.008)
for x in [-.14,.14]:
 box('Tasset',(x,-.08,.92),(.13,.105,.18),steel,'pelvis',.025)
box('Correia diagonal',(0,-.142,1.30),(.045,.02,.38),leather,'spine',.006,(0,.65,0))
ell('Pescoço',(0,0,1.48),(.071,.064,.09),skin,'head')
ell('Cabeça',(0,-.008,1.65),(.092,.082,.123),skin,'head',24,16)
ell('Mandíbula',(0,-.018,1.593),(.077,.071,.067),skin,'head')
ell('Cabelo',(0,.017,1.716),(.096,.085,.078),hair,'head',24,12)
ell('Nuca',(0,.055,1.651),(.09,.048,.10),hair,'head')
ell('Nariz',(0,-.094,1.644),(.023,.026,.047),skin,'head')
for sg in [-1,1]:
 ell('Orelha',(sg*.099,-.001,1.641),(.021,.024,.039),skin,'head')
 ell('Olho',(sg*.037,-.087,1.667),(.018,.009,.008),eye,'head')
 box('Sobrancelha',(sg*.037,-.089,1.684),(.041,.008,.009),hair,'head',.003)
ell('Barba',(0,-.049,1.575),(.067,.05,.046),hair,'head')
for side,sg in [('L',1),('R',-1)]:
 x=sg*.105
 taper('Calça', (x,0,.96),(x,0,.49),.081,.066,cloth,'thigh.'+side)
 ell('Coxa de aço',(x,-.03,.755),(.08,.068,.18),steel,'thigh.'+side)
 ell('Joelho',(x,-.04,.515),(.079,.076,.083),rim,'shin.'+side)
 taper('Forro da greva',(x,0,.51),(x,0,.075),.063,.056,cloth,'shin.'+side)
 taper('Greva',(x,0,.49),(x,0,.092),.073,.057,steel,'shin.'+side)
 box('Faixa de couro',(x,0,.362),(.149,.146,.035),leather,'shin.'+side,.009)
 ell('Cano da bota',(x,0,.115),(.068,.073,.083),leather,'foot.'+side)
 ell('Bota',(x,-.065,.078),(.074,.154,.071),leather,'foot.'+side)
 box('Sola',(x,-.065,.023),(.147,.286,.034),dark,'foot.'+side,.011)
 ell('Biqueira',(x,-.159,.067),(.071,.07,.046),steel,'foot.'+side)
 x=sg*.255
 ell('Ombreira',(x,0,1.432),(.104,.114,.092),steel,'upper.'+side)
 for z in [1.37,1.32]:
  ell('Lâmina de ombro',(x,0,z),(.087,.096,.052),dark,'upper.'+side)
 taper('Braço',(x,0,1.40),(x,0,1.14),.074,.052,cloth,'upper.'+side)
 ell('Cotovelo',(x,-.006,1.14),(.063,.068,.063),steel,'fore.'+side)
 taper('Forro do antebraço',(x,0,1.145),(x,0,.86),.053,.047,cloth,'fore.'+side)
 taper('Braçadeira',(x,0,1.12),(x,0,.895),.067,.052,steel,'fore.'+side)
 ell('Mão',(x,0,.822),(.052,.049,.076),leather,'hand.'+side)
# Sword is rigidly bound to right hand; aligned with grip, not warped by interpolation.
x=-.255
box('Empunhadura',(x,0,.80),(.032,.039,.19),leather,'hand.R',.007)
box('Guarda',(x,0,.7),(.19,.035,.032),brass,'hand.R',.008)
box('Lâmina',(x,0,.425),(.065,.019,.50),rim,'hand.R',.005)
taper('Ponta',(x,0,.177),(x,0,.105),.032,0,rim,'hand.R')
# Keyframe the actual skeleton using analytic two-bone leg IK. Foot trajectory
# exactly cancels root travel during stance, with an aerial phase each half-cycle.
N=24; FPS=30; T=N/FPS; SPEED=2.70; STANCE=.39; STEP=SPEED*T*STANCE
def ik(hip,ankle,l1,l2):
 d=ankle-hip; dist=d.length; u=d.normalized()
 if dist>l1+l2-.0001: dist=l1+l2-.0001
 a=(l1*l1-l2*l2+dist*dist)/(2*dist); h=sqrt(max(0,l1*l1-a*a))
 f=Vector((0,-1,0)); normal=(f-u*f.dot(u)).normalized()
 return hip+u*a+normal*h
def pose(n,h,t):
 b=rig.pose.bones[n]; rest=arm_data.bones[n].matrix_local.to_3x3()
 d0=(bones[n][1]-bones[n][0]).normalized();d=(t-h).normalized()
 m=(d0.rotation_difference(d).to_matrix()@rest).to_4x4();m.translation=h
 b.matrix=m;bpy.context.view_layer.update()
def foot(q):
 if q<STANCE: return STEP*(.5-q/STANCE),.080
 a=(q-STANCE)/(1-STANCE)
 # smooth swing; slope at touchdown/liftoff matches stance derivative
 f=-STEP*.5+STEP*(a*a*(3-2*a)) - STEP*(1-STANCE)/STANCE*(a*(1-a)*(1-2*a))
 z=.080+.24*sin(pi*a)**1.4
 return f,z
contacts=[]
for frame in range(N+1):
 p=frame/N;phi=2*pi*p
 bpy.context.scene.frame_set(frame+1)
 hipz=.87+.032*cos(4*pi*(p-.45))
 sway=.016*sin(phi)
 pelvis=v(sway,0,hipz)
 spine=pelvis+v(0,0,.13)
 lean=.052
 shoulder=spine+v(0,-lean,.40)
 pose('root',v(0,0,0),v(0,0,.2))
 pose('pelvis',pelvis,spine);pose('spine',spine,shoulder)
 pose('head',shoulder+v(0,-.008,.03),shoulder+v(0,-.015,.36))
 for side,sg,q in [('L',1,p%1),('R',-1,(p+.5)%1)]:
  f,z=foot(q);hip=pelvis+v(sg*.105,0,0);ankle=v(sg*.105,-f,z)
  knee=ik(hip,ankle,.47,.42)
  pose('thigh.'+side,hip,knee);pose('shin.'+side,knee,ankle)
  # Feet stay horizontal for midstance, with subtle heel/toe roll only in swing.
  ang=0 if q<STANCE else .20*sin(2*pi*(q-STANCE)/(1-STANCE))
  pose('foot.'+side,ankle,ankle+v(0,-.19*cos(ang),.19*sin(ang)))
  sh=shoulder+v(sg*.25,0,-.012)
  # Opposite arm/leg swing. Sword side slightly restrained.
  swing=(.42 if side=='L' else .27)*cos(2*pi*q)
  elbow=sh+v(sg*.024,.295*sin(swing),-.295*cos(swing))
  bend=.82 if side=='L' else .45
  fore_ang=swing-bend
  wrist=elbow+v(-sg*.016,.27*sin(fore_ang),-.27*cos(fore_ang))
  pose('upper.'+side,sh,elbow);pose('fore.'+side,elbow,wrist)
  # Right hand remains aligned downward/back, keeping the blade out of the ground.
  hand_ang=fore_ang*.45 if side=='R' else fore_ang
  pose('hand.'+side,wrist,wrist+v(0,.12*sin(hand_ang),-.12*cos(hand_ang)))
  contacts.append((frame,side,q,f,z))
 for b in rig.pose.bones:
  b.rotation_mode='QUATERNION'
  for prop in ['location','rotation_quaternion','scale']:b.keyframe_insert(prop,frame=frame+1,group=b.name)
action=rig.animation_data.action;action.name='Run_Grounded_270cms'
for fc in action.fcurves:
 for k in fc.keyframe_points:k.interpolation='LINEAR'
scene=bpy.context.scene;scene.render.fps=FPS;scene.frame_start=1;scene.frame_end=N+1;scene.frame_set(1)
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'Guerreiro-Rig-Prototipo.blend'))
bpy.ops.export_scene.gltf(filepath=str(OUT/'Guerreiro-Rig-Prototipo.glb'),export_format='GLB',export_animations=True,export_skins=True,export_yup=True,export_anim_slide_to_zero=True)
# sanity check planted trajectory over each full contact sample interval
errs=[]
for side in ['L','R']:
 rows=[r for r in contacts if r[1]==side]
 for a,b in zip(rows,rows[1:]):
  if a[2]<STANCE and b[2]<STANCE and b[2]>a[2]:
   errs.append(abs((b[3]-a[3])+SPEED/FPS))
print('STANCE_VALIDATION max horizontal slide m=',max(errs),'samples=',len(errs))
