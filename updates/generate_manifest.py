#!/usr/bin/env python3
"""Generate full web release manifest; publish only after QA and compatibility review."""
import argparse,hashlib,json,re
from pathlib import Path
root=Path(__file__).resolve().parents[1]
web=root/'src/App/Web'
p=argparse.ArgumentParser()
p.add_argument('--version',required=True)
p.add_argument('--build',type=int,required=True)
p.add_argument('--min-native-build',type=int,required=True)
p.add_argument('--check',action='store_true')
a=p.parse_args()
assert re.fullmatch(r'\d{1,5}\.\d{1,5}\.\d{1,5}',a.version)
assert 0<a.min_native_build<=a.build<=99999999
files=[]
for f in sorted(web.rglob('*')):
 if f.is_symlink(): raise ValueError(f'Symlink not permitted: {f}')
 if not f.is_file(): continue
 rel=f.relative_to(web).as_posix()
 assert all(re.fullmatch(r'[A-Za-z0-9_-][A-Za-z0-9_.-]*',part) for part in rel.split('/')),rel
 data=f.read_bytes();assert 0<len(data)<=10_000_000,rel
 files.append({'path':rel,'size':len(data),'sha256':hashlib.sha256(data).hexdigest()})
assert 0<len(files)<=256 and sum(f['size'] for f in files)<=80_000_000
assert len({f['path'].lower() for f in files})==len(files)
assert {'index.html','auraforge-ui-state.js','auraforge-update.js'}<={f['path'] for f in files}
manifest=json.dumps(dict(schema=1,version=a.version,build=a.build,minNativeBuild=a.min_native_build,files=files),indent=2)+'\n'
dest=root/'updates/web-manifest.json'
if a.check:
 assert dest.read_text()==manifest,'Manifest does not match all web assets'
else:
 dest.write_text(manifest)
print(f'{a.version}/{a.build}: {len(files)} verified assets, {sum(f["size"] for f in files)} bytes')
