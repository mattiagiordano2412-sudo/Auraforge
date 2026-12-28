"""Synthetic import is inert and photo save is atomic across photo+rewards."""
import io,json,os
from datetime import date
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(5000)
    errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
    p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    day=date.today().isoformat()
    current={'schema':1,'name':'Previous','onboardingCompleted':True,'date':day,'meals':[], 'targets':{'kcal':2100},'profile':{'name':'Previous','age':24},'settings':{'apiKey':'gsk_fixture_local','locationConsent':False,'rest':60}, 'life':{'axios':{'status':'disconnected','linked':False}}}
    p.evaluate('([k,o])=>localStorage.setItem(k,JSON.stringify(o))',[KEY,current]);p.reload()
    def raw():return p.evaluate('k=>localStorage.getItem(k)',KEY)
    def state():return json.loads(raw())
    def click(a):p.locator(a).first.click()
    def upload(archive):
        if p.locator('#importJson').count()==0:click('[data-a=settings]')
        p.locator('#importJson').set_input_files({'name':'test.json','mimeType':'application/json','buffer':json.dumps({'state':archive}).encode()})
    original=raw()
    upload({**current,'profile':{'__proto__':{'polluted':True}}})
    p.wait_for_function("document.querySelector('#toast').textContent.includes('struttura riservata')")
    assert raw()==original and p.evaluate('({}).polluted===undefined')
    attack='x\" onerror=\"window.photoInjection=1\" data-x=\"'
    attribute='0\" autofocus onfocus=\"window.weightInjection=1\" data-x=\"'
    imported={**current,'settings':{'apiKey':'gsk_fixture_import','rest':150,'locationConsent':True},'beforePhoto':attack,'goalPhoto':'https://example.invalid/leak','weightGoal':attribute,'photos':[{'id':'legacy-p','date':'<img onerror=window.dateInjection=1 src=x>','url':attack}]}
    p.once('dialog',lambda dialog:dialog.accept());upload(imported)
    p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).settings.rest===150",arg=KEY)
    assert state()['settings']['apiKey']=='gsk_fixture_local' and not state()['settings']['locationConsent']
    assert state()['beforePhoto']==attack and state()['photos'][0]['url']==attack
    click('[data-a=settings]')
    assert p.locator('#goalWeight').get_attribute('onfocus') is None
    click('[data-a=close]');click('[data-id=progressi]')
    assert not p.locator('img[onerror]').count()
    click('[data-a=references]')
    assert not p.locator('img[onerror]').count()
    assert not p.locator('img[src*="example.invalid"]').count()
    assert p.evaluate('!window.photoInjection&&!window.weightInjection&&!window.dateInjection')
    click('[data-a=close]');click('[data-a=photoProgress]')
    # Native/browser storage errors must not grant an unearned photo mission.
    before=state();p.evaluate("""k=>{window.originalSet=Storage.prototype.setItem;Storage.prototype.setItem=function(name,value){if(name===k)throw new DOMException('full','QuotaExceededError');return originalSet.call(this,name,value);}}""",KEY)
    buf=io.BytesIO();Image.new('RGB',(16,16),(255,100,10)).save(buf,format='PNG');payload={'name':'test.png','mimeType':'image/png','buffer':buf.getvalue()}
    p.locator('#progressGallery').set_input_files(payload)
    p.wait_for_function("/Foto non salvata|Memoria locale piena/.test(document.querySelector('#toast').textContent)")
    assert state()==before
    p.evaluate('()=>{Storage.prototype.setItem=window.originalSet}')
    p.locator('#progressGallery').set_input_files([]);p.locator('#progressGallery').set_input_files(payload)
    p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).photos.length===2",arg=KEY)
    after=state();assert after['baseXp']==before['baseXp']+250 and after['aura']==before['aura']+60
    assert after['rewarded'].count('special:1')==1
    p.reload();assert state()['photos']==after['photos'] and state()['baseXp']==after['baseXp']
    # Export shouldn't reveal local key and still retains the legitimately portable rest preference.
    click('[data-a=settings]')
    with p.expect_download() as ev: click('[data-a=export]')
    envelope=json.loads(ev.value.path().read_text());assert envelope['state']['settings']['apiKey']=='' and envelope['state']['settings']['rest']==150
    assert len(envelope['state']['photos'])==2
    assert not errors,errors
    print('PASS prototype guard, inert imported image/attributes/date, local credential retention, failed photo save rollback, one reward, export/restart')
