"""Download exact CC0 files; verify size and checksum before Godot import."""
import json, pathlib, subprocess, hashlib, concurrent.futures
root=pathlib.Path(__file__).resolve().parent
items=json.loads((root/'assets_manifest.json').read_text())
items.append(dict(path='art/character/rogue.glb', url='https://raw.githubusercontent.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0/672074b73ba276876a19e8816ecdc5241817ab47/addons/kaykit_character_pack_adventures/Characters/gltf/Rogue_Hooded.glb',sha256='93e6e25213009952276d9cf34f5d96a243767334c66f280db0433ddfabb91545',size=3597652))
def check(path,row):
 if not path.is_file() or path.stat().st_size!=row['size']: return False
 digest=hashlib.sha256 if 'sha256' in row else hashlib.md5
 return digest(path.read_bytes()).hexdigest()==row.get('sha256',row.get('md5'))
def download(row):
 path=root/row['path']; path.parent.mkdir(parents=True,exist_ok=True)
 if not check(path,row):
  subprocess.run(['curl','-fLsS','--retry','2','--max-time','90',row['url'],'-o',str(path)],check=True)
 if not check(path,row): raise ValueError('Asset checksum failed: '+row['path'])
with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
 list(pool.map(download,items))
print('Verified',len(items),'CC0 asset files')
