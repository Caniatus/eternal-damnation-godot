"""Remove closed helmet from licensed rigged Plate Armour Knight; preserve skin and animations.
No Blender dependency. Modifies only index lists and armor material; original source remains intact."""
import json, struct, pathlib
root=pathlib.Path(__file__).resolve().parent
source=root/'art/character/knight_source.glb'
b=source.read_bytes()
n=struct.unpack_from('<I',b,12)[0]
j=json.loads(b[20:20+n]); blob=bytearray(b[28+n:])
assert j['asset']['extras']['license']=='CC BY 4.0'
assert [a['name'] for a in j['animations']]==['Idle','Walk','Run']
def accessor(i):
 a=j['accessors'][i];v=j['bufferViews'][a['bufferView']]
 fmt={5121:'B',5123:'H',5125:'I',5126:'f'}[a['componentType']]
 arity={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}[a['type']]
 fmt='<'+fmt*arity
 base=v.get('byteOffset',0)+a.get('byteOffset',0)
 stride=v.get('byteStride',struct.calcsize(fmt))
 return [struct.unpack_from(fmt,blob,base+stride*k) for k in range(a['count'])]
parts=j['meshes'][0]['primitives']
new=[]
for p in parts:
 idx=p['material'];name=j['materials'][idx]['name']
 if name in ['Gilt','Slit','Plume_Red','Plume_White']: continue
 if name=='Plate':
  xyz=accessor(p['attributes']['POSITION']);ix=[t[0] for t in accessor(p['indices'])]
  keep=[]
  for i in range(0,len(ix),3):
   tri=ix[i:i+3]
   # All helmet geometry lives above neckline; leave gorget and torso intact.
   if sum(xyz[v][1] for v in tri)/3 > 1.555 and all(abs(xyz[v][0])<.17 for v in tri): continue
   keep.extend(tri)
  assert len(keep)<len(ix) and len(keep)>len(ix)*.7
  blob.extend(b'\0'*((-len(blob))%4)); offset=len(blob)
  blob.extend(struct.pack('<'+'H'*len(keep),*keep))
  j['bufferViews'].append({'buffer':0,'byteOffset':offset,'byteLength':len(keep)*2,'target':34963})
  j['accessors'].append({'bufferView':len(j['bufferViews'])-1,'componentType':5123,'count':len(keep),'type':'SCALAR'})
  p['indices']=len(j['accessors'])-1
  print('Plate triangles retained',len(keep)//3,'of',len(ix)//3)
  m=j['materials'][idx]['pbrMetallicRoughness']
  m.update(baseColorFactor=[.36,.39,.42,1],roughnessFactor=.57,metallicFactor=.65)
 new.append(p)
j['meshes'][0]['primitives']=new
j['asset']['copyright']+='. Modified: helmet removed, steel aged, gameplay integration by Eternal Damnation.'
blob.extend(b'\0'*((-len(blob))%4))
j['buffers'][0]['byteLength']=len(blob)
raw=json.dumps(j,separators=(',',':')).encode();raw+=b' '*((-len(raw))%4)
out=struct.pack('<4sII',b'glTF',2,12+8+len(raw)+8+len(blob))+struct.pack('<I4s',len(raw),b'JSON')+raw+struct.pack('<I4s',len(blob),b'BIN\0')+blob
(root/'art/character/knight.glb').write_bytes(out)
