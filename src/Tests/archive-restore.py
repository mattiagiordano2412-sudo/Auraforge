"""Synthetic local archive restore: cancel, invalid, quota, and successful migration."""
import json, os
from datetime import date
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(4500)
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    today=date.today().isoformat()
    current={'schema':1,'name':'Previous','onboardingCompleted':True,'date':today,'meals':[], 'targets':{'kcal':2100},'profile':{'name':'Previous'},'workoutArchive':[{'id':'prior','localDate':today,'setsLogged':[]}]}
    p.evaluate('([k,o])=>localStorage.setItem(k,JSON.stringify(o))',[KEY,current]);p.reload()
    def raw():return p.evaluate('k=>localStorage.getItem(k)',KEY)
    def show():
        if p.locator('#importJson').count()==0:p.locator('[data-a=settings]').first.click()
    def upload(archive):
        show()
        p.locator('#importJson').set_input_files({'name':'test.json','mimeType':'application/json','buffer':json.dumps({'state':archive}).encode()})
    prior=raw()
    migrated={'schema':1,'name':'Restored','date':today,'onboardingCompleted':True,'meals':[], 'targets':{'kcal':2500},'profile':{'name':'Restored'},'coins':81,'photos':[{'id':'legacy-p'}], 'workoutArchive':[{'id':i,'localDate':today,'setsLogged':[]} for i in range(501)]}
    upload({**migrated,'workoutArchive':{}})
    p.wait_for_function("document.querySelector('#toast').textContent.includes('Archivio non valido')")
    assert raw()==prior
    upload({**migrated,'workoutArchive':[None]})
    p.wait_for_function("document.querySelector('#toast').textContent.includes('Archivio non valido')")
    assert raw()==prior
    p.once('dialog',lambda dialog:dialog.dismiss())
    upload(migrated);p.wait_for_timeout(300);assert raw()==prior
    p.evaluate("""k=>{window.originalSet=Storage.prototype.setItem;Storage.prototype.setItem=function(name,value){if(name===k)throw new DOMException('full','QuotaExceededError');return originalSet.call(this,name,value);}}""",KEY)
    p.once('dialog',lambda dialog:dialog.accept())
    upload(migrated)
    p.wait_for_function("document.querySelector('#toast').textContent.includes('Memoria locale piena')")
    assert raw()==prior
    assert p.locator('#importJson').count()==1
    p.evaluate('()=>{Storage.prototype.setItem=window.originalSet}')
    p.once('dialog',lambda dialog:dialog.accept())
    upload(migrated)
    p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).name==='Restored'",arg=KEY)
    data=json.loads(raw());assert data['aura']==81 and len(data['workoutArchive'])==501
    assert data['photos'][0]['id']=='legacy-p'
    p.reload();assert json.loads(raw())['name']=='Restored'
    assert not errors,errors
    print('PASS invalid archive retains current state, cancelled import, quota failure, 501-workout legacy backup, preserved photo record and restart')
