#!/usr/bin/env python3
"""Build a public, data-only update feed for the owner-controlled repository.
The digest detects damage, not authorship. The app pins the HTTPS repo path.
Never include personal information, API credentials, prompts containing private data,
or code. This program only prepares files, never publishes or uploads."""
import argparse, base64, hashlib, json, math, pathlib, re
from sign_catalogue import validate as validate_foods
ROOT=pathlib.Path(__file__).resolve().parents[1]
GROUPS={
    'homeOrder':['energy','actions','training','balance'],
    'mealOrder':['day','nutrition','actions','recipe','history'],
    'moneyOrder':['business','month','balance','add','expenses','goals','history'],
    'navOrder':['today','money','gym','meals','profile'],
}
NUMBERS={'headerSize':(25,40),'headingSize':(28,44),'calorieSize':(30,48),
         'ringSize':(36,56),'spacing':(8,22),'homeSpacing':(10,24),'cardRadius':(10,28),
         'cardPadding':(12,22),'buttonHeight':(48,64),'workoutTitleSize':(24,36),'demoHeight':(120,240)}
LABELS=['photoAction','addAction','techniqueAction','alternativeAction','recipeAction']
DEFAULT={**GROUPS,'headerSize':31,'headingSize':38,'calorieSize':38,'ringSize':46,
         'spacing':13,'homeSpacing':17,'cardRadius':20,'cardPadding':16,
         'buttonHeight':52,'workoutTitleSize':29,'demoHeight':150,
         'showPreviousSet':True,'autoAdvance':False,'weightStep':2.5,'restExtension':15,
         'recipeServings':2,'recipeStyle':'balanced','photoAction':'Scatta pasto',
         'addAction':'Aggiungi','techniqueAction':'Tecnica','alternativeAction':'Macchina occupata?',
         'recipeAction':'Genera ricetta'}
def validate(p):
    required={'schema','catalogVersion','minimumAppBuild','latestAppBuild','foods','releaseNotes'}
    if type(p)!=dict or not required.issubset(p) or set(p)-required-{'runtime','media'} or p['schema']!=2:
        raise ValueError('schema 2 richiesto')
    legacy={k:p[k] for k in required};legacy['schema']=1;validate_foods(legacy)
    r=p.get('runtime')
    if r is not None:
        if type(r)!=dict or set(r)!=set(DEFAULT): raise ValueError('runtime incompleto o sconosciuto')
        for k,options in GROUPS.items():
            v=r[k]
            if type(v)!=list or len(v)!=len(options) or sorted(v)!=sorted(options): raise ValueError('ordine non valido: '+k)
        for k,(lo,hi) in NUMBERS.items():
            v=r[k]
            if type(v) not in (int,float) or not math.isfinite(v) or not lo<=v<=hi:raise ValueError('dimensione non valida: '+k)
        for k in ('showPreviousSet','autoAdvance'):
            if type(r[k]) is not bool:raise ValueError('opzione non valida: '+k)
        if type(r['weightStep']) not in (int,float) or r['weightStep'] not in [0.5,1,1.25,2,2.5,5]:raise ValueError('incremento non valido')
        if type(r['restExtension']) is not int or not 5<=r['restExtension']<=60:raise ValueError('timer non valido')
        if type(r['recipeServings']) is not int or not 1<=r['recipeServings']<=8:raise ValueError('porzioni non valide')
        if r['recipeStyle'] not in ('balanced','quick','simple'):raise ValueError('stile ricetta non valido')
        for k in LABELS:
            v=r[k]
            if not isinstance(v,str) or not 1<=len(v)<=32 or v!=v.strip() or any(ord(c)<32 or ord(c)==127 for c in v) or 'gsk_' in v.lower() or '://' in v:raise ValueError('etichetta non valida')
    media=p.get('media',[])
    if type(media)!=list or len(media)>24:raise ValueError('media non validi')
    seen=set();total=0
    allowed={x.stem for x in (ROOT/'App/Exercise').glob('*.gif')}
    for m in media:
        if type(m)!=dict or set(m)!={'asset','gif'} or m['asset'] not in allowed or m['asset'] in seen: raise ValueError('asset non valido')
        seen.add(m['asset']);raw=base64.b64decode(m['gif'],validate=True)
        if not raw.startswith((b'GIF89a',b'GIF87a')) or not 13<len(raw)<=2_000_000:raise ValueError('GIF non valida')
        w,h=int.from_bytes(raw[6:8],'little'),int.from_bytes(raw[8:10],'little')
        if not 1<=w<=768 or not 1<=h<=768:raise ValueError('dimensione GIF non valida')
        total+=len(raw)
    if total>10_000_000:raise ValueError('media troppo grandi')
    if re.search(r'gsk_[a-zA-Z0-9]{20,}|apify_api_[a-zA-Z0-9]{20,}|-----BEGIN .*PRIVATE KEY-----',json.dumps(p)):raise ValueError('segreto non ammesso')
def encode(p,previous_version):
    validate(p)
    if p['catalogVersion']<=previous_version:raise ValueError('versione non crescente')
    raw=json.dumps(p,ensure_ascii=False,allow_nan=False,separators=(',',':'),sort_keys=True).encode()
    encoded=json.dumps({'payload':base64.b64encode(raw).decode(),'sha256':base64.b64encode(hashlib.sha256(raw).digest()).decode()},separators=(',',':')).encode()
    if len(encoded)>18_000_000:raise ValueError('pacchetto troppo grande')
    return encoded
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--payload',type=pathlib.Path,required=True)
    parser.add_argument('--out',type=pathlib.Path,required=True)
    parser.add_argument('--previous-version',required=True,type=int)
    args=parser.parse_args()
    with args.out.open('xb') as f:f.write(encode(json.loads(args.payload.read_text()),args.previous_version))
