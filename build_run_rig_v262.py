"""V2.6.2: continuous articulated texture mesh from approved V2.4 raster art.
No optical flow, interpolation of source frames, or generative replacement.
Each pose is constructed from projected leg IK and original textured parts.
"""
from PIL import Image, ImageDraw
import cv2, numpy as np, math, json, pathlib, hashlib
ROOT=pathlib.Path(__file__).parent/'art'/'warrior'
src=Image.open(ROOT/'V2.4-run-atlas.png').convert('RGBA')
idle=Image.open(ROOT/'V2.4-idle-atlas.png').convert('RGBA')
dirs=['S','SW','W','NW','N','NE','E','SE']
# Hand-authored source landmarks (hip, knee, ankle, sole) and silhouette
# of the exposed leg. Torso mask includes original tabard and weapon.
specs=[
 ((94,115),(94,143),(94,162),(94,172),[(82,113),(103,114),(109,137),(104,152),(102,170),(88,174),(85,153),(83,139)],[(45,42),(135,42),(135,113),(114,126),(109,136),(101,126),(90,115),(79,133),(70,129),(65,120),(53,151),(42,153),(39,145),(51,99)]),
 ((85,116),(77,142),(71,159),(67,172),[(76,113),(96,112),(99,130),(87,148),(85,164),(78,174),(54,174),(54,164),(65,153),(65,136)],[(52,43),(132,43),(136,105),(126,122),(116,138),(102,139),(95,119),(84,117),(77,122),(67,112),(46,146),(38,145),(38,137),(53,108)]),
 ((89,116),(77,140),(64,159),(61,171),[(82,112),(103,117),(93,133),(82,149),(76,164),(72,174),(48,174),(42,163),(54,156),(61,140),(70,126)],[(50,41),(118,41),(128,101),(135,125),(126,142),(117,142),(106,131),(98,116),(88,115),(76,119),(49,136),(45,137),(46,131),(62,115),(60,110),(47,106),(44,96)]),
 ((105,123),(116,145),(124,161),(128,172),[(96,115),(118,119),(128,141),(137,158),(140,168),(128,175),(117,168),(109,150),(96,135)],[(61,42),(120,42),(131,93),(134,107),(145,135),(140,136),(127,117),(123,124),(113,136),(103,148),(90,140),(81,125),(77,111),(61,113),(45,115),(43,101),(60,92)]),
 ((96,118),(96,144),(95,161),(95,173),[(84,115),(108,117),(112,143),(105,159),(104,173),(86,174),(83,158),(82,141)],[(54,43),(138,43),(141,108),(136,115),(148,146),(145,147),(130,119),(119,119),(117,135),(109,139),(99,128),(92,122),(84,133),(76,139),(69,135),(73,114),(53,112)]),
 ((88,120),(72,144),(60,162),(56,173),[(77,114),(99,117),(100,134),(82,148),(71,166),(65,174),(53,174),(49,163),(57,149),(65,135)],[(59,42),(135,42),(136,115),(153,146),(148,149),(129,127),(119,119),(116,136),(100,145),(91,136),(87,126),(72,133),(68,127),(58,133),(53,126),(60,114)]),
 ((99,119),(113,141),(126,160),(133,172),[(91,115),(112,116),(121,135),(128,151),(144,161),(146,169),(135,174),(120,170),(115,153),(102,138)],[(65,41),(132,41),(136,98),(123,109),(117,120),(135,154),(133,159),(125,158),(105,127),(97,122),(90,132),(77,140),(67,133),(66,115),(55,111),(59,92)]),
 ((95,118),(100,142),(110,162),(112,173),[(85,114),(106,116),(113,138),(118,157),(126,164),(123,174),(107,176),(98,167),(92,151),(85,133)],[(55,41),(135,42),(142,111),(124,125),(118,130),(110,125),(99,117),(86,129),(76,134),(65,125),(61,116),(48,150),(43,153),(43,144),(53,105)])
]
idle_legs=[
 ((108,126),(108,141),(109,158),(112,167),[(99,122),(119,123),(120,143),(117,156),(121,164),(117,170),(103,170),(100,160),(100,143)]),
 ((104,125),(106,141),(106,157),(105,169),[(95,121),(115,121),(121,140),(116,156),(117,164),(111,171),(98,171),(96,164),(98,148),(94,138)]),
 ((98,123),(98,139),(97,157),(92,168),[(89,120),(111,120),(110,139),(107,153),(108,161),(100,169),(82,169),(80,165),(88,158),(88,142),(86,131)]),
 ((87,126),(85,140),(84,157),(80,168),[(77,121),(98,121),(99,140),(94,151),(94,164),(89,170),(71,170),(67,165),(77,157),(76,140)]),
 ((107,126),(107,140),(109,157),(111,169),[(97,122),(118,122),(119,140),(118,152),(121,163),(118,171),(100,171),(98,159),(98,141)]),
 ((104,125),(104,141),(108,157),(113,168),[(95,121),(116,122),(116,139),(117,155),(127,160),(126,166),(114,171),(101,169),(99,159),(95,140)]),
 ((95,123),(96,141),(98,157),(104,168),[(85,120),(103,120),(108,139),(107,153),(118,160),(117,167),(104,170),(91,168),(88,156),(86,142)]),
 ((82,125),(82,142),(83,158),(88,169),[(73,122),(92,123),(93,140),(94,157),(101,164),(99,170),(83,171),(72,166),(72,152),(72,140)])
]
def masked(im,poly):
    m=Image.new('L',(192,192)); ImageDraw.Draw(m).polygon(poly,fill=255)
    a=np.array(im); a[:,:,3]=np.minimum(a[:,:,3],np.array(m))
    return a
def segment(im, a,b, before=5,after=6,width=19):
    a=np.array(a,float); b=np.array(b,float)
    u=(b-a)/np.linalg.norm(b-a); v=np.array([-u[1],u[0]])
    return masked(Image.fromarray(im),[tuple(a-u*before+v*width),tuple(b+u*after+v*width),tuple(b+u*after-v*width),tuple(a-u*before-v*width)])
def warp(im, a,b,c,d, thickness=1.0):
    a,b,c,d=map(lambda p:np.array(p,dtype=float),(a,b,c,d))
    u=(b-a)/max(np.linalg.norm(b-a),0.1); v=np.array([-u[1],u[0]])
    t=(d-c)/max(np.linalg.norm(d-c),0.1); w=np.array([-t[1],t[0]])
    M=cv2.getAffineTransform(np.float32([a,b,a+v*10]),np.float32([c,d,c+w*10*thickness]))
    # premultiply before sampling to avoid dark alpha fringes
    p=im.astype(np.float32)/255; p[:,:,:3]*=p[:,:,3:4]
    p=cv2.warpAffine(p,M,(192,192),flags=cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT)
    p[:,:,:3]/=np.maximum(p[:,:,3:4],1e-7)
    return Image.fromarray(np.clip(p*255+.5,0,255).astype('uint8'),'RGBA')
def translate(im,dx,dy):
    return warp(im,(0,0),(0,1),(dx,dy),(dx,dy+1))
def composite(dest, im, dark=1):
    if dark!=1:
        a=np.array(im); a[:,:,:3]=(a[:,:,:3]*dark).astype('uint8'); im=Image.fromarray(a)
    dest.alpha_composite(im)
# Continuous textured mesh: one strip per leg, without independently warped
# thigh/shin rectangles. Shared edge vertices remove knee and ankle seams.
from scipy.interpolate import RBFInterpolator
def remap_rgba(im,mx,my):
    p=im.astype(np.float32)/255.;p[:,:,:3]*=p[:,:,3:4]
    p=cv2.remap(p,mx.astype(np.float32),my.astype(np.float32),cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT)
    p[:,:,:3]/=np.maximum(p[:,:,3:4],1e-7)
    return Image.fromarray(np.clip(p*255+.5,0,255).astype(np.uint8),'RGBA')
def rotation(a):
    return np.array([[math.cos(a),-math.sin(a)],[math.sin(a),math.cos(a)]])
def unit(v):
    return v/max(np.linalg.norm(v),1e-6)
def cross_section(t,h,k,a):
    # Quadratic join around the knee, tangent-continuous rather than a folded paper corner.
    if t<.35: return h+(k-h)*t/.5
    if t>.65: return k+(a-k)*(t-.5)/.5
    u=(t-.35)/.3
    p0=h+(k-h)*.7;p2=k+(a-k)*.3
    return (1-u)**2*p0+2*u*(1-u)*k+u*u*p2
def strip_leg(leg,H,K,A,F,h,k,a,f,pitch):
    H,K,A,F,h,k,a,f=map(lambda v:np.array(v,float),(H,K,A,F,h,k,a,f))
    R=rotation(pitch)
    # Rigid boot: rotate about sole contact, then join shin at the same ankle.
    # Source cross sections are horizontal; shared target ankle section is
    # exactly the boot transform, so the two materials meet without a gap.
    a=f+R@(A-F)
    start=H-np.array([0.,6.]); end=A
    top=h+unit(h-k)*6
    ys=np.linspace(start[1],end[1],25)
    sc=[];dc=[]
    for y in ys:
        if y<=K[1]:
            t=.5*(y-start[1])/(K[1]-start[1])
            x=np.interp(y,[start[1],K[1]],[start[0],K[0]])
        else:
            t=.5+.5*(y-K[1])/(A[1]-K[1])
            x=np.interp(y,[K[1],A[1]],[K[0],A[0]])
        c=cross_section(t,top,k,a)
        dt=.005; tangent=unit(cross_section(min(1,t+dt),top,k,a)-cross_section(max(0,t-dt),top,k,a))
        n=np.array([tangent[1],-tangent[0]])
        # Keep left/right texture orientation even with a strongly folded knee.
        # Keep the lateral material axis consistently oriented. When a
        # leg is heavily foreshortened, use a bounded shear rather than flipping.
        n=unit(np.array([max(.48,abs(n[0])),np.clip(n[1],-.75,.75)]))
        blend=max(0.,(t-.80)/.20)
        n=unit((1-blend)*n+blend*(R@np.array([1.,0.])))
        if t<.15:n=unit(n*(t/.15)+np.array([1.,0.])*(1-t/.15))
        # Source pants retain their width, rather than stretching with the links.
        width=.95 if t<.5 else .97
        width=width*(1-blend)+blend
        sc.append([np.array([x-19,y]),np.array([x+19,y])])
        dc.append([c-n*19*width,c+n*19*width])
    # One additional rigid strip for the whole boot, including original toe/heel.
    y=190.;x=A[0]
    sc.append([np.array([x-19,y]),np.array([x+19,y])])
    dc.append([f+R@(sc[-1][0]-F),f+R@(sc[-1][1]-F)])
    mx=np.full((192,192),-1.,np.float32);my=mx.copy()
    def tri(source,target):
        source=np.float32(source);target=np.float32(target)
        if abs(cv2.contourArea(target))<.05:return
        x0=max(0,int(np.floor(target[:,0].min())));x1=min(191,int(np.ceil(target[:,0].max())))
        y0=max(0,int(np.floor(target[:,1].min())));y1=min(191,int(np.ceil(target[:,1].max())))
        if x1<x0 or y1<y0:return
        xx,yy=np.meshgrid(np.arange(x0,x1+1),np.arange(y0,y1+1))
        b=np.stack([xx-target[0,0],yy-target[0,1]],axis=-1)
        mat=np.stack([target[1]-target[0],target[2]-target[0]],axis=1)
        uv=b@np.linalg.inv(mat).T
        inside=(uv[:,:,0]>=-.008)&(uv[:,:,1]>=-.008)&(uv.sum(axis=-1)<=1.008)
        src=source[0]+uv[:,:,0,None]*(source[1]-source[0])+uv[:,:,1,None]*(source[2]-source[0])
        wx=mx[y0:y1+1,x0:x1+1];wy=my[y0:y1+1,x0:x1+1]
        wx[inside]=src[:,:,0][inside];wy[inside]=src[:,:,1][inside]
    for n in range(len(sc)-1):
        for corners in ((0,1,2),(1,3,2)):
            s0=[*sc[n],*sc[n+1]];d0=[*dc[n],*dc[n+1]]
            tri([s0[z] for z in corners],[d0[z] for z in corners])
    return remap_rgba(leg,mx,my),a
# Source landmarks for continuous upper-body deformation. Each tuple holds
# weapon shoulder/elbow/grip/tip and free shoulder/elbow/hand. Small hand
# trajectories move the sword as a rigid object, rather than bending its blade.
arms=[
 ((75,77),(64,94),(58,109),(43,150),(113,76),(120,91),(111,105)),
 ((80,76),(68,90),(62,104),(39,141),(113,77),(120,91),(108,106)),
 ((88,76),(84,96),(82,109),(49,135),(96,79),(96,96),(64,101)),
 ((119,77),(124,91),(126,101),(141,134),(84,78),(81,97),(62,104)),
 ((112,76),(122,92),(128,109),(144,143),(76,78),(67,95),(65,106)),
 ((111,77),(111,98),(111,120),(144,157),(81,77),(77,90),(77,98)),
 ((88,77),(83,97),(85,118),(133,161),(103,76),(113,91),(123,92)),
 ((73,77),(65,94),(61,106),(43,149),(116,76),(122,92),(120,105))
]
def upper_pose(body,i,bodyhip,dx,dy,t,forward):
    hip=np.array(bodyhip,float);target=hip+np.array([dx,dy])
    # Lean into travel; shoulders counter-rotate as the legs exchange support.
    lean=.06*(-forward[0])+.029*math.sin(4*math.pi*t)
    R=rotation(lean)
    def rigid(p):return target+R@(np.array(p,float)-hip)
    ws,we,wg,wt,fs,fe,fh=map(lambda p:np.array(p,float),arms[i])
    # image-plane projection of sagittal arm swing; the weapon arm is restrained by its mass
    swing=math.sin(2*math.pi*(t+.09))
    wdelta=forward*5.2*swing+np.array([0.,1.9*swing])
    fdelta=-forward*9.0*swing+np.array([0.,-3.8*swing])
    # blade & hand share one rigid rotation about hand; blade support points keep its straight edge.
    bladeR=rotation(.045*swing)
    src_pts=[];dst_pts=[]
    def add(p,q):
        p=np.array(p,float);q=np.array(q,float)
        if min((np.linalg.norm(p-v) for v in src_pts),default=1e3)>2:
            src_pts.append(p);dst_pts.append(q)
    for p in [(25,30),(165,30),(25,175),(165,175),(96,30),(96,175),hip,
              (hip[0]-11,hip[1]-21),(hip[0]+11,hip[1]-21),(hip[0],hip[1]-40),
              (hip[0],hip[1]-58),(hip[0],hip[1]+14)]:
        add(p,rigid(p))
    for shoulder,elbow,hand,delta in [(ws,we,wg,wdelta),(fs,fe,fh,fdelta)]:
        add(shoulder,rigid(shoulder))
        add(elbow,rigid(elbow)+delta*.45)
        add(hand,rigid(hand)+delta)
        # local control points retain forearm and glove proportions.
        for off in ((-4,0),(4,0),(0,4)):
            add(hand+off,rigid(hand+off)+delta)
    for u in (.25,.50,.75,1.0):
        p=wg+(wt-wg)*u
        q=rigid(wg)+wdelta+bladeR@(rigid(p)-rigid(wg))
        add(p,q)
        normal=unit(np.array([-(wt-wg)[1],(wt-wg)[0]]))
        for off in (-3.1,3.1):
            edge=p+normal*off
            add(edge,rigid(wg)+wdelta+bladeR@(rigid(edge)-rigid(wg)))
    # Inverse thin-plate interpolation, sampled only over the sprite.
    # Local controls deform the original continuous silhouette instead of
    # cutting pieces from the arm/weapon; no optical-flow or generated artwork.
    src_pts=np.array(src_pts);dst_pts=np.array(dst_pts)
    rbf=RBFInterpolator(dst_pts,src_pts,kernel='thin_plate_spline',smoothing=.35)
    yy,xx=np.mgrid[0:192,0:192]
    uv=rbf(np.stack([xx,yy],axis=-1).reshape(-1,2)).reshape(192,192,2)
    return remap_rgba(body,uv[:,:,0],uv[:,:,1])
# Side projection of the original camera: ground slope sqrt(1/3), vertical sqrt(2/3).
# Distance-calibrated planted sole moves back at exactly the root travel during stance.
CYCLE=1.80
PIXEL=.0115
ANGLE_ELEV=math.atan(1/math.sqrt(2))
sin_el=math.sin(ANGLE_ELEV); cos_el=math.cos(ANGLE_ELEV)
atlas=Image.new('RGBA',(1536,2304))
manifest=json.loads((ROOT/'manifest-v26.json').read_text())
run={'atlas':'V2.6.2-run-atlas.png','loop':True,'direction_frames':{}}
report={}
for i,d in enumerate(dirs):
    im=src.crop((i*192,0,(i+1)*192,192))
    bodyhip,_,_,_,_,body_mask=specs[i]
    H,K,A,F,leg_mask=idle_legs[i]
    leg=masked(idle.crop((i*192,0,(i+1)*192,192)),leg_mask)
    if i==7:
        H,K,A,F,leg_mask=idle_legs[1]
        leg=masked(idle.crop((192,0,384,192)),leg_mask)[:,::-1].copy()
        H,K,A,F=[(191-p[0],p[1]) for p in (H,K,A,F)]
    body=masked(im,body_mask)
    if i==6:
        body=masked(im,[(65,41),(132,41),(136,98),(123,109),(112,118),(102,124),(97,121),(90,132),(77,140),(67,133),(66,115),(55,111),(59,92)])
        blade=masked(im,[(87,118),(91,116),(132,157),(134,160),(130,160)])
        body=np.array(Image.alpha_composite(Image.fromarray(body),Image.fromarray(blade)))
    thigh=segment(leg,H,K,5,4,12); shin=segment(leg,K,A,4,3,11); boot=segment(leg,A,F,3,2,17)
    ang=i*math.pi/4; forward=np.array([-math.sin(ang),math.cos(ang)*sin_el]); lateral=np.array([math.cos(ang),math.sin(ang)*sin_el])
    hipx=float(bodyhip[0]); hipy=float(bodyhip[1])-12; center=np.array([96.,164.])
    # Keep body centered horizontally; individual source views vary in profile.
    body_dx=96-hipx
    records=[]
    for j in range(12):
        t=j/12
        # Double support is replaced by a short aerial phase twice per cycle.
        bob=-3.1*math.cos(4*math.pi*(t-5/12))
        pelvis=np.array([96.,hipy+bob])
        poses=[]
        for side,phase in ((-1,t),(1,(t+.5)%1)):
            stance=.38; travel=CYCLE/PIXEL*stance
            if phase < stance:
                fwd=travel/2-(CYCLE/PIXEL)*phase; lift=0.
            else:
                u=(phase-stance)/(1-stance)
                fwd=-travel/2+travel*(u*u*(3-2*u))
                lift=20*math.sin(math.pi*u)**1.45
                # Earlier heel recovery and extended reach before landing.
                lift*=1.0+.19*math.sin(2*math.pi*u)
            # IK in sagittal plane: knee points forward, ankle is plant/swing target.
            # Each leg is posed with 2 equal-length links, no image blending.
            zhip=(164-hipy-bob)/cos_el; za=10+lift
            dx=fwd; dz=za-zhip
            reach=math.hypot(dx,dz); L=math.hypot((164-hipy)/cos_el-10, CYCLE/PIXEL*.38/2)/2+0.3
            reach=min(reach,2*L-.01)
            dxn=dx/max(math.hypot(dx,dz),.01); dzn=dz/max(math.hypot(dx,dz),.01)
            rise=math.sqrt(max(0,L*L-(reach/2)**2))
            rise=min(rise,5.5+7.5*math.sin(math.pi*phase/stance) if phase<stance else 22.0)
            knee_f=dxn*reach/2-dzn*rise; knee_z=zhip+dzn*reach/2+dxn*rise
            h=pelvis+lateral*side*7
            k=center+lateral*side*7+forward*knee_f-np.array([0,knee_z*cos_el])
            sole=center+lateral*side*7+forward*fwd-np.array([0,lift*cos_el])
            ankle=sole+np.array(A)-np.array(F)
            # Toe-off and recovery rotate the original rigid boot around the sole.
            # Sagittal flexion is visible primarily in side/diagonal projections.
            if phase < stance:
                pitch=math.radians(-12+29*(phase/stance)**2)*(-forward[0])
            else:
                pitch=math.radians(23*math.sin(math.pi*u)-12*u)*(-forward[0])
            poses.append((float(sole[1]),side,h,k,ankle,sole,phase<stance,pitch))
        dest=Image.new('RGBA',(192,192))
        for _,side,h,k,a,f,contact,pitch in sorted(poses,key=lambda v:v[0]):
            shade=.91 if side==(-1 if lateral[1]>=0 else 1) else 1
            leg_img,_=strip_leg(leg,H,K,A,F,h,k,a,f,pitch)
            composite(dest,leg_img,shade)
        composite(dest,upper_pose(body,i,bodyhip,body_dx,bob-12,t,forward))
        index=i*12+j; atlas.paste(dest,((index%8)*192,(index//8)*192))
        records.append({'frame':j,'feet':[{'x':round(float(p[5][0]),2),'y':round(float(p[5][1]),2),'contact':p[6]} for p in poses]})
    run['direction_frames'][d]={'count':12,'start_index':i*12,'durations_ms':[round(1000*CYCLE/3.1/12)]*12,'anchor_y':[164]*12}
    report[d]=records
manifest['project']='Eternal Damnation V2.6.2'
manifest['actions']['run']=run
manifest['run_source']='V2.4 original raster; continuous textured leg mesh with smooth knee joins and ankle roll, coordinated upper-body deformation, 12 direct poses in 8 projections; no optical flow.'
atlas.save(ROOT/'V2.6.2-run-atlas.png',optimize=True)
(ROOT/'manifest-v262.json').write_text(json.dumps(manifest,indent=2)+'\n')
(pathlib.Path(__file__).parent/'run_pose_report_v262.json').write_text(json.dumps(report,indent=2)+'\n')
# Every pose distinct within its directional cycle.
for i in range(8):
    hashes=set()
    for j in range(12):
        n=i*12+j; crop=atlas.crop((n%8*192,n//8*192,(n%8+1)*192,(n//8+1)*192))
        hashes.add(hashlib.sha256(crop.tobytes()).hexdigest())
        bbox=crop.getchannel("A").getbbox(); assert bbox and bbox[0]>0 and bbox[1]>0 and bbox[2]<192 and bbox[3]<192, (i,j,bbox)
    assert len(hashes)==12
print('96 distinct direct-articulated poses generated.')
