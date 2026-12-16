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
print('Verified',len(items),'CC0 asset files')

# Explicit mipmap import descriptors for the 15 PBR maps, to avoid sparkling at distance.
# Godot path hashing matches the imported resource cache naming convention.
for path in sorted((root/'art/textures').glob('*.jpg')):
    rel='res://'+path.relative_to(root).as_posix()
    digest=hashlib.md5(rel.encode()).hexdigest()
    target='res://.godot/imported/'+path.name+'-'+digest+'.ctex'
    descriptor=path.with_suffix(path.suffix+'.import')
    if descriptor.exists():
        text=descriptor.read_text()
        text=text.replace('mipmaps/generate=false','mipmaps/generate=true')
    else:
        text='[remap]\nimporter="texture"\ntype="CompressedTexture2D"\npath="'+target+'"\nmetadata={ "vram_texture": false }\n\n[deps]\nsource_file="'+rel+'"\ndest_files=["'+target+'"]\n\n[params]\ncompress/mode=0\nmipmaps/generate=true\ndetect_3d/compress_to=0\n'
    descriptor.write_text(text)
