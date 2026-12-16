"""Motion-compensated in-between frames for original approved sprite atlases.
All existing poses are copied byte-for-byte (decoded RGBA pixels).
Only the intermediate frames are synthesized using bidirectional optical flow.
This is an offline authoring tool, not a runtime dependency.
"""
from pathlib import Path
import json
import numpy as np
import cv2
from PIL import Image
root=Path(__file__).resolve().parent/'art/warrior'
base=json.loads((root/'manifest.json').read_text())
m=json.loads(json.dumps(base))
m['project']='Eternal Damnation V2.6'
m['source']='V2.4 original raster poses preserved; new intermediate motion-compensated frames, no model substitution.'
gridx,gridy=np.meshgrid(np.arange(192,dtype=np.float32),np.arange(192,dtype=np.float32))
def middle(a,b):
    def gray(im):
        data=np.asarray(im,dtype=np.float32)
        alpha=data[:,:,3:4]/255.
        rgb=(data[:,:,:3]*alpha+24*(1-alpha)).astype('uint8')
        return cv2.cvtColor(rgb,cv2.COLOR_RGB2GRAY)
    ga,gb=gray(a),gray(b)
    # Dense bidirectional flow; both source poses contribute to the middle pose.
    f=cv2.calcOpticalFlowFarneback(ga,gb,None,0.5,4,15,4,7,1.5,0)
    g=cv2.calcOpticalFlowFarneback(gb,ga,None,0.5,4,15,4,7,1.5,0)
    def warp(im,flow):
        rgba=np.asarray(im,dtype=np.float32)/255.
        rgba[:,:,:3]*=rgba[:,:,3:4]
        return cv2.remap(rgba,gridx-.5*flow[:,:,0],gridy-.5*flow[:,:,1],cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT)
    aa,bb=warp(a,f),warp(b,g)
    q=(aa+bb)*.5
    q[:,:,:3]/=np.maximum(q[:,:,3:4],.00001)
    q=np.clip(q*255+.5,0,255).astype('uint8')
    return Image.fromarray(q,'RGBA')
for action in ('walk','run'):
    spec=base['actions'][action]
    atlas=Image.open(root/spec['atlas']).convert('RGBA')
    total=sum(int(v['count'])*2 if spec['loop'] else int(v['count'])*2-1 for v in spec['direction_frames'].values())
    output=Image.new('RGBA',(1536,192*((total+7)//8)))
    cursor=0
    def put(im,i): output.paste(im,((i%8)*192,(i//8)*192))
    new=m['actions'][action]
    new['atlas']=f'V2.6-{action}-atlas.png'
    for col,d in enumerate(base['dirs']):
        old=spec['direction_frames'][d]; n=old['count']; frames=[atlas.crop((192*col,192*i,192*(col+1),192*(i+1))) for i in range(n)]
        times=[]
        for i,fr in enumerate(frames):
            put(fr,cursor+2*i)
            if i<n-1 or spec['loop']:
                inter=middle(fr,frames[(i+1)%n])
                put(inter,cursor+2*i+1)
                ms=old['durations_ms'][i];times.extend([ms//2,ms-ms//2])
            else: times.append(old['durations_ms'][i])
        new['direction_frames'][d]={'count':len(times),'durations_ms':times,'start_index':cursor}
        cursor+=len(times)
    output.save(root/new['atlas'],optimize=True)
    print(action,output.size,(root/new['atlas']).stat().st_size)
# Foot contact metadata and attack timing (the original attack art is untouched).
for action,spec in m['actions'].items():
    im=Image.open(root/spec['atlas']).convert('RGBA')
    for col,d in enumerate(m['dirs']):
        info=spec['direction_frames'][d]; ys=[]
        for idx in range(info['count']):
            if 'start_index' in info:
                cell=info['start_index']+idx; x,y=cell%8,cell//8
            else: x,y=col,idx
            alpha=im.crop((192*x,192*y,192*(x+1),192*(y+1))).getchannel('A')
            box=alpha.crop((45,120,147,192)).point(lambda q:255 if q>144 else 0).getbbox()
            ys.append(max(171,min(175,120+box[3]-1)) if box else 173)
        info['anchor_y']=ys
        if action=='attack':
            info['durations_ms']=[130,180,110,230] if info['count']==4 else [80,90,100,90,80,80,100,130]
            info['impact_frame']=2 if info['count']==4 else 4
(root/'manifest-v26.json').write_text(json.dumps(m,indent=2)+'\n')
print('Total',sum(x['count'] for a in m['actions'].values() for x in a['direction_frames'].values()))
