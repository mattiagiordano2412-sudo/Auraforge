#!/usr/bin/env python3
"""Offline Ed25519 signer. Private keys remain outside the app/project."""
import argparse, base64, json, os, pathlib, subprocess, tempfile, math, unicodedata, re

def run(*args, data=None):
    return subprocess.run(['openssl',*args],input=data,stdout=subprocess.PIPE,stderr=subprocess.PIPE,check=True).stdout

def public_key(key):
    der=run('pkey','-in',str(key),'-pubout','-outform','DER')
    if len(der)!=44 or der[:12]!=bytes.fromhex('302a300506032b6570032100'):
        raise ValueError('Richiesta chiave Ed25519')
    return der[-32:]

def validate(p):
    expected={'schema','catalogVersion','minimumAppBuild','latestAppBuild','foods','releaseNotes'}
    if type(p)!=dict or set(p)!=expected or p['schema']!=1: raise ValueError('Schema non valido')
    versions=[p[k] for k in ('catalogVersion','minimumAppBuild','latestAppBuild')]
    if not all(type(v)==int and 1<=v<=10**9 for v in versions) or versions[1]>versions[2]:raise ValueError('Versioni non valide')
    if type(p['foods'])!=list or len(p['foods'])>5000:raise ValueError('Catalogo non valido')
    notes=p['releaseNotes']
    if not isinstance(notes,str) or len(notes)>2000 or any(unicodedata.category(c)=='Cc' and c!='\n' for c in notes):raise ValueError('Note non valide')
    names=set()
    # Read the original offline catalogue from Swift source so the signer rejects collisions too.
    src=(pathlib.Path(__file__).resolve().parents[1]/'App/Native/ForgeModels.swift').read_text()
    catalogue=src.split('let foods:[Food] = ',1)[1].split('// Schema 3',1)[0]
    def norm(s):return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if not unicodedata.combining(c)).strip()
    builtins={norm(n) for n in re.findall(r'\.init\("([^"]+)"',catalogue)}
    for f in p['foods']:
        if type(f)!=dict or set(f)!={'name','kcal','protein','carbs','fat'}:raise ValueError('Alimento non valido')
        name=f['name']
        if not isinstance(name,str) or name!=name.strip() or not 1<=len(name)<=100 or 'gsk_' in name.lower() or any(unicodedata.category(c)=='Cc' for c in name):raise ValueError('Nome non valido')
        k=norm(name)
        if k in names or k in builtins:raise ValueError('Nome duplicato o integrato')
        names.add(k)
        kcal,protein,carbs,fat=[f[k] for k in ('kcal','protein','carbs','fat')]
        for v,limit in zip((kcal,protein,carbs,fat),(1000,100,100,100)):
            if type(v) not in (int,float) or not math.isfinite(v) or not 0<=v<=limit:raise ValueError('Valore nutrizionale non valido')
        if protein+carbs+fat>105 or (kcal==0 and protein+carbs+fat>0):raise ValueError('Macro non validi')

def sign(payload,key,out,previous_version):
    obj=json.loads(payload.read_bytes())
    if obj.get('schema') in (2,3):
        # Import lazily to avoid circular module initialization.
        from publish_feed import validate as validate_runtime
        validate_runtime(obj)
    else:
        validate(obj)
    if obj['catalogVersion']<=previous_version:raise ValueError('Versione non crescente')
    raw=json.dumps(obj,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode()
    public=public_key(key)
    with tempfile.TemporaryDirectory() as d:
        path=pathlib.Path(d)/'data.json';path.write_bytes(raw)
        sig=run('pkeyutl','-sign','-inkey',str(key),'-rawin','-in',str(path))
        if len(sig)!=64:raise ValueError('Firma non valida')
        envelope=json.dumps({'payload':base64.b64encode(raw).decode(),'signature':base64.b64encode(sig).decode()},separators=(',',':')).encode()
        if len(envelope)>18_000_000:raise ValueError('Pacchetto troppo grande')
    # Never overwrite an existing published artifact silently.
    with out.open('xb') as f:f.write(envelope)
    return base64.b64encode(public).decode()

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--key',type=pathlib.Path,required=True)
    parser.add_argument('--payload',type=pathlib.Path,required=True)
    parser.add_argument('--out',type=pathlib.Path,required=True)
    parser.add_argument('--previous-version',required=True,type=int)
    args=parser.parse_args()
    if args.previous_version<0:parser.error('Versione precedente non valida')
    print('Chiave pubblica:',sign(args.payload,args.key,args.out,args.previous_version))
if __name__=='__main__':main()
