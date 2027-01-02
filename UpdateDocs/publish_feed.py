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
    if type(p)!=dict or not required.issubset(p) or set(p)-required-{'runtime','media','features','videos'} or p['schema'] not in (2,3) or (('features' in p or 'videos' in p) and p['schema']!=3):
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
    if 'features' in p:
        pack=p['features']
        if type(pack)!=dict or set(pack)!={'pages'} or type(pack['pages'])!=list or len(pack['pages'])>12:raise ValueError('funzioni non valide')
        pages=pack['pages'];ids=[page.get('id') for page in pages]
        def goodid(v):return isinstance(v,str) and re.fullmatch(r'[a-z0-9_-]{1,40}',v)
        def goodtext(v,limit):return isinstance(v,str) and 1<=len(v)<=limit and '://' not in v and 'gsk_' not in v.lower() and all(ord(c)>=32 and ord(c)!=127 for c in v)
        def bounded(v):return type(v) in (int,float) and math.isfinite(v) and abs(v)<=1_000_000_000
        def rule(r,inputs):
            if type(r)!=dict or set(r)!={'instructions'} or type(r['instructions'])!=list or not 1<=len(r['instructions'])<=64:return False
            depth=0
            for i in r['instructions']:
                if type(i)!=dict or set(i)-{'op','value','key'}:return False
                op=i.get('op')
                if op=='constant':
                    if not bounded(i.get('value')) or 'key' in i:return False
                    depth+=1
                elif op=='input' or op=='metric':
                    allowed=inputs if op=='input' else ['kcalRemaining','proteinRemaining','kcalConsumed','proteinConsumed','dailyKcal','dailyProtein','monthlyBalance','workoutCount']
                    if i.get('key') not in allowed or 'value' in i:return False
                    depth+=1
                else:
                    if set(i)!={'op'}:return False
                    need=1 if op in ('absolute','round') else 3 if op=='choose' else 2 if op in ('add','subtract','multiply','divide','minimum','maximum','greater','less','equal') else 999
                    if depth<need:return False
                    depth-=need-1
                if depth>24:return False
            return depth==1
        if not all(goodid(v) for v in ids) or len(set(ids))!=len(ids):raise ValueError('ID pagina non valido')
        for page in pages:
            if set(page)!={'id','title','fields','blocks'} or not goodtext(page['title'],64) or type(page['fields'])!=list or len(page['fields'])>16 or type(page['blocks'])!=list or not 1<=len(page['blocks'])<=32:raise ValueError('pagina non valida')
            fields={};inputs=set()
            for f in page['fields']:
                if type(f)!=dict or set(f)-{'id','label','kind','minimum','maximum','step','initial'} or not goodid(f.get('id')) or f['id'] in fields or not goodtext(f.get('label'),64):raise ValueError('campo non valido')
                fields[f['id']]=f
                if f.get('kind')=='number':
                    if not all(bounded(f.get(k)) for k in ('minimum','maximum','step','initial')) or not f['minimum']<f['maximum'] or not 0<f['step']<=f['maximum']-f['minimum'] or not f['minimum']<=f['initial']<=f['maximum']:raise ValueError('campo numerico non valido')
                    inputs.add(f['id'])
                elif f.get('kind')=='toggle':
                    if f.get('initial') not in (0,1) or set(f)&{'minimum','maximum','step'}:raise ValueError('toggle non valido')
                    inputs.add(f['id'])
                elif f.get('kind')!='text' or set(f)&{'minimum','maximum','step','initial'}:raise ValueError('campo testo non valido')
            blockids=set()
            for b in page['blocks']:
                if type(b)!=dict or set(b)-{'id','kind','title','field','unit','rule','visibleWhen','action','destination'} or not goodid(b.get('id')) or b['id'] in blockids:raise ValueError('blocco non valido')
                blockids.add(b['id']);kind=b.get('kind')
                if 'title' in b and not goodtext(b['title'],280) or 'unit' in b and not goodtext(b['unit'],12) or 'visibleWhen' in b and not rule(b['visibleWhen'],inputs):raise ValueError('testo o condizione non valida')
                if kind=='field':
                    if b.get('field') not in fields or set(b)&{'title','unit','rule','action','destination'}:raise ValueError('campo assente')
                elif kind=='text':
                    if 'title' not in b or set(b)&{'field','unit','rule','action','destination'}:raise ValueError('testo non valido')
                elif kind=='result':
                    if 'title' not in b or not rule(b.get('rule'),inputs) or set(b)&{'field','action','destination'}:raise ValueError('risultato non valido')
                elif kind=='link':
                    if 'title' not in b or b.get('destination') not in ids or set(b)&{'field','unit','rule','action'}:raise ValueError('link non valido')
                elif kind=='button':
                    if 'title' not in b or set(b)&{'unit','destination'} or b.get('action') not in ('save','reset','set','recipe','photo','workout','business'):raise ValueError('azione non valida')
                    if b['action']=='set':
                        if b.get('field') not in inputs or not rule(b.get('rule'),inputs):raise ValueError('scrittura non valida')
                    elif set(b)&{'field','rule'}:raise ValueError('azione non valida')
                else:raise ValueError('blocco sconosciuto')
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
    videos=p.get('videos',[])
    if type(videos)!=list or len(videos)>24:raise ValueError('video non validi')
    for v in videos:
        if type(v)!=dict or set(v)!={'asset','mp4'} or v['asset'] not in allowed or v['asset'] in seen:raise ValueError('video non valido')
        seen.add(v['asset']);raw=base64.b64decode(v['mp4'],validate=True)
        if not 16<=len(raw)<=2_000_000 or raw[4:8]!=b'ftyp':raise ValueError('MP4 non valido')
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
