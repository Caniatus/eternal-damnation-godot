"""Download exact CC0 files; verify size and checksum before Godot import."""
import json, pathlib, subprocess, hashlib, concurrent.futures
root=pathlib.Path(__file__).resolve().parent
items=json.loads((root/'assets_manifest.json').read_text())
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
print('Verified',len(items),'licensed asset files')
subprocess.run(['python3',str(root/'adapt_knight.py')],check=True)
(root/'art/character/knight_source.glb').unlink()
