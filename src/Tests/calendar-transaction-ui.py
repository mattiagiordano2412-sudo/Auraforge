"""Calendar legacy corruption and native-rejection tests with synthetic archive."""
import json,os,datetime
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
today=datetime.date.today().isoformat()
fixture={'schema':1,'meals':[],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24},'date':today,'fx':{'events':[]},'settings':{'liquidGlass':False}}
url=(Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri()
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(4000);p.route('https://**/*',lambda r:r.abort());errors=[];p.on('pageerror',lambda e:errors.append(str(e)))
    p.add_init_script('window.__forgeState='+json.dumps(json.dumps(fixture))+''';window.saved=JSON.parse(window.__forgeState);window.rejectSave=false;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{if(msg.type==='save'){if(window.rejectSave)return false;window.saved=JSON.parse(msg.json);return true;}if(msg.type==='nativeGlassDock')return false;if(msg.type==='steps')return {steps:0};if(msg.type==='axiosDiagnostics')return {linked:false,credentialsSaved:false};if(msg.type==='notificationStatus')return {granted:false,status:'denied'};return true;}}}};''')
    p.goto(url);p.click('[data-a=settings]');p.click('[data-a=fxOpen][data-id=Calendar]');p.locator('#fxEvent').fill('Visita QA');p.locator('#fxTime').fill('14:15')
    p.evaluate('window.rejectSave=true');p.click('[data-a=fxEventAdd]');p.wait_for_function("document.querySelector('#toast').textContent.includes('Salvataggio non riuscito')")
    assert p.evaluate('saved.fx.events.length')==0 and p.locator('#fxEvent').input_value()=='Visita QA'
    p.evaluate('window.rejectSave=false');p.click('[data-a=fxEventAdd]');p.wait_for_function('saved.fx.events.length===1')
    p.wait_for_function("document.querySelector('.sheet-body').textContent.includes('Visita QA')")
    assert p.evaluate('saved.fx.events[0].createdOn')==today
    p.evaluate('window.rejectSave=true');p.once('dialog',lambda d:d.accept());p.click('[data-a=fxCalendarItem]');p.wait_for_function("document.querySelector('#toast').textContent.includes('Salvataggio non riuscito')")
    assert p.evaluate('saved.fx.events.length')==1 and p.locator('[data-a=fxCalendarItem]').count()==1
    p.evaluate('window.rejectSave=false');p.once('dialog',lambda d:d.accept());p.click('[data-a=fxCalendarItem]');p.wait_for_function('saved.fx.events.length===0')
    assert not errors,errors
    malformed=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce');malformed.route('https://**/*',lambda r:r.abort());malformed.goto(url)
    fixture['fx']['events']={'old':'unreadable event data'}
    malformed.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[KEY,fixture]);malformed.reload()
    malformed.click('[data-a=settings]');malformed.click('[data-a=fxOpen][data-id=Calendar]')
    assert 'non sono leggibili' in malformed.inner_text('.sheet-body')
    malformed.locator('#fxEvent').fill('Should not overwrite');malformed.click('[data-a=fxEventAdd]')
    assert malformed.evaluate('k=>JSON.parse(localStorage.getItem(k)).fx.events',KEY)=={'old':'unreadable event data'}
    malformed.click('[data-a=close]');assert malformed.locator('#bottom [data-id=home]').is_visible()
    print('CALENDAR_TRANSACTION_OK native rejection/confirmed retry, deletion rollback, malformed archive preserved and navigable')
