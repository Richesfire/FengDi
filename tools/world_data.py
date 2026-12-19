"""Package the ten offline rasters. Run from a complete checkout after changing terrain data."""
from pathlib import Path
import gzip, hashlib, json, os, tempfile
ROOT=Path(__file__).resolve().parents[1]/'game'
FILES=('raw/dem.bin','raw/dem2k.bin','raw/dem_map.bin','raw/dem_map_lo.bin','raw/land_mask.bin',
       'generated/landform_id.bin','generated/map_color.bin','generated/map_shade.bin',
       'generated/region_guanzhong_300m.bin','generated/region_taihang_300m.bin')
BLOCK=32*1024*1024
def sha(b):
    return hashlib.sha256(b).hexdigest()
def pack(game=ROOT):
    dest=game/'world_data'
    dest.mkdir(exist_ok=True)
    (dest/'.gdignore').touch()
    manifest={}
    for name in FILES:
        file=game/'data'/name
        buf=file.read_bytes()
        if not buf or buf.startswith(b'version https://git-lfs'):
            raise ValueError(name)
        parts=[]
        for start in range(0,len(buf),BLOCK):
            data=buf[start:start+BLOCK]
            part=f'{file.stem}.{start//BLOCK:02d}.gz'
            compressed=gzip.compress(data,compresslevel=6,mtime=0)
            (dest/part).write_bytes(compressed)
            parts.append({'file':part,'bytes':len(data),'sha256':sha(data)})
        manifest[name]={'bytes':len(buf),'sha256':sha(buf),'parts':parts}
    (dest/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n', encoding='utf8')
def restore(game=ROOT,verify=False):
    dest=game/'world_data'
    manifest=json.loads((dest/'manifest.json').read_text(encoding='utf8'))
    if set(manifest)!=set(FILES):
        raise ValueError('World data manifest does not match expected file list')
    for name,entry in manifest.items():
        target=game/'data'/name
        if target.is_file() and not verify:
            continue
        target.parent.mkdir(parents=True,exist_ok=True)
        digest=hashlib.sha256()
        with tempfile.NamedTemporaryFile(dir=target.parent,delete=False) as tmp:
            path=Path(tmp.name)
            try:
                for i,p in enumerate(entry['parts']):
                    part=f'{target.stem}.{i:02d}.gz'
                    if p['file']!=part:
                        raise ValueError(part)
                    data=gzip.decompress((dest/part).read_bytes())
                    if len(data)!=p['bytes'] or sha(data)!=p['sha256']:
                        raise ValueError('Damaged world data: '+part)
                    tmp.write(data)
                    digest.update(data)
                tmp.close()
                if digest.hexdigest()!=entry['sha256'] or path.stat().st_size!=entry['bytes']:
                    raise ValueError(name)
                if not target.exists():
                    os.rename(path,target)
                    print('Restored',name)
                elif sha(target.read_bytes())!=entry['sha256']:
                    raise ValueError('Local data differs from package: '+name)
            finally:
                tmp.close()
                path.unlink(missing_ok=True)
if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pack',action='store_true')
    parser.add_argument('--verify',action='store_true')
    args=parser.parse_args()
    if args.pack:
        pack()
    restore(verify=args.verify or args.pack)
    print('World data OK')
