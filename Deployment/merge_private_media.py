#!/usr/bin/env python3
"""Merge user-provided exercise resources into an UNSIGNED device IPA, before signing.
No network/upload, no executable changes. Verify all untouched entries byte-for-byte."""
from pathlib import Path
import argparse, hashlib, zipfile, json, plistlib, copy
ASSETS=set('panca_piana_bilanciere lat_machine shoulder_press_manubri curl_manubri alzate_laterali piegamenti rematore_cavo curl_cavo leg_press leg_curl_seduto goblet_squat leg_extension crunch_macchina shoulder_press_macchina squat_corpo_libero tapis_roulant'.split())
APP='Payload/AuraForge.app/'
def sha(b):return hashlib.sha256(b).hexdigest()
def merge(base,media,output):
    if output.exists():raise ValueError('Output already exists')
    with zipfile.ZipFile(media) as m:
        expect={'manifest.json'}|{f'Exercise/{asset}.{ext}' for asset in ASSETS for ext in ('mp4','png')}
        if len(m.namelist())!=len(expect) or set(m.namelist())!=expect or m.testzip():raise ValueError('Invalid media archive')
        manifest=json.loads(m.read('manifest.json'))
        assets=manifest['assets']
        if len(assets)!=16 or {x['asset'] for x in assets}!=ASSETS:raise ValueError('Unexpected exercises')
        additions={}
        for row in assets:
            asset=row['asset'];movie=m.read(f'Exercise/{asset}.mp4');poster=m.read(f'Exercise/{asset}.png')
            if movie[4:8]!=b'ftyp' or not poster.startswith(b'\x89PNG\r\n\x1a\n') or sha(movie)!=row['mp4_sha256'] or sha(poster)!=row['poster_sha256']:raise ValueError('Media checksum or format mismatch')
            if (row['width'],row['height'],row['fps'],row['frames'])!=(480,360,50,240):raise ValueError('Unexpected dimensions')
            additions[APP+f'Exercise/{asset}.mp4']=movie;additions[APP+f'Exercise/{asset}.png']=poster
    removals={APP+f'Exercise/{asset}.gif' for asset in ASSETS}|set(additions)
    with zipfile.ZipFile(base) as original:
        names=original.namelist()
        if original.testzip() or len(set(names))!=len(names) or APP+'AuraForge' not in names or APP+'Info.plist' not in names:raise ValueError('Invalid base IPA')
        info=plistlib.loads(original.read(APP+'Info.plist'))
        if info.get('CFBundleIdentifier')!='it.auraforge.personal' or int(info.get('CFBundleVersion','0'))<84:raise ValueError('Requires video-capable AuraForge B84 or newer')
        if any('/_CodeSignature/' in n or n.endswith('/embedded.mobileprovision') for n in names):raise ValueError('Only unsigned IPA accepted')
        with zipfile.ZipFile(output,'x',zipfile.ZIP_DEFLATED) as out:
            for entry in original.infolist():
                if entry.filename not in removals:out.writestr(copy.copy(entry),original.read(entry))
            for path,body in sorted(additions.items()):out.writestr(path,body)
        with zipfile.ZipFile(output) as out:
            if out.testzip():raise ValueError('New IPA corrupted')
            wanted=set(names)-removals|set(additions)
            if set(out.namelist())!=wanted:raise ValueError('File set mismatch')
            for n in set(names)-removals:
                if original.read(n)!=out.read(n):raise ValueError('Changed unrelated resource: '+n)
            for n,b in additions.items():
                if out.read(n)!=b:raise ValueError('Media mismatch: '+n)
    print(f'16 video e 16 poster integrati; {output.stat().st_size} bytes, SHA256 {sha(output.read_bytes())}')
if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('base',type=Path);ap.add_argument('media',type=Path);ap.add_argument('output',type=Path)
    a=ap.parse_args();merge(a.base,a.media,a.output)
