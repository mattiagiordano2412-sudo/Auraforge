"""Simulated native bridge, not actual iOS: refusal, rapid duplicate claim, retry, malformed legacy missions."""
import json,os,datetime
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'; today=datetime.date.today().isoformat()
fixture={'schema':1,'meals':[],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24},'date':today,'baseXp':100,'aura':20,'fx':{'events':[{'id':'one','title':'QA','date':today,'time':'10:00','createdOn':today}],'dailyAI':{'date':today,'ids':['organize']}},'settings':{'liquidGlass':False}}
url=(Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri()
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3500);errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.add_init_script('window.__forgeState='+json.dumps(json.dumps(fixture))+''';window.saved=JSON.parse(window.__forgeState);window.nativeRequests=[];window.rejectSave=false;window.pauseSave=false;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeRequests.push(msg);switch(msg.type){case 'save':if(window.pauseSave)await new Promise(r=>setTimeout(r,200));if(window.rejectSave) return false;window.saved=JSON.parse(msg.json);return true;case 'notificationStatus':case 'backgroundGPSStatus':case 'permissions':case 'locationPermission':case 'mediaPermission':return {granted:false,status:'denied',precise:false};case 'nativeGlassDock':return false;case 'cloudStatus':return {available:false};case 'axiosDiagnostics':return {linked:false,credentialsSaved:false};case 'steps':return {steps:0};default:return true;}}}}};''')
    p.goto(url)
    def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    click('settings');click('fxOpen','[data-id="Rpg"]');p.wait_for_timeout(300)
    # Native rejects. State and visible progress must roll back, claim stays retryable.
    p.evaluate('()=>{window.rejectSave=true;window.pauseSave=true}');click('fxMissionClaim','[data-id="organize"]');p.wait_for_function("document.querySelector('#toast').textContent.includes('Missione non salvata')")
    assert p.evaluate('()=>saved.baseXp')==100 and '0 / 100 XP' in p.inner_text('.sheet-body') and ctrl('fxMissionClaim').is_visible()
    # Successful delayed save: two synchronous click events must not duplicate XP or writes.
    p.evaluate('''()=>{window.rejectSave=false;window.nativeRequests=[];const b=document.querySelector('[data-a=fxMissionClaim]');b.click();b.click()}''')
    p.wait_for_function('()=>saved.baseXp===110');p.wait_for_function("!document.querySelector('[data-a=fxMissionClaim]')")
    assert p.evaluate('()=>saved.aura')==22 and '10 / 100 XP' in p.inner_text('.sheet-body')
    key='dailyAI:'+today+':organize';assert p.evaluate('k=>saved.rewarded.filter(x=>x===k).length',key)==1
    assert p.evaluate('()=>nativeRequests.filter(m=>m.type===\'save\'&&JSON.parse(m.json).rewarded?.some(x=>x.includes(\'dailyAI:\'))).length')==1
    click('close');click('settings');click('ios217Open');click('ios217Test','[data-id="gps"]');p.wait_for_function("document.querySelector('.sheet-body').textContent.includes('Consenti Posizione precisa')")
    click('ios217Test','[data-id="camera"]');p.wait_for_function("document.querySelector('.sheet-body').textContent.includes('Non autorizzata')")
    assert not p.evaluate("()=>nativeRequests.some(m=>m.type==='groq'||m.type==='currentCoordinates')") and not errors,errors
    # Malformed legacy mission archive must not crash or fabricate claims.
    bad=json.loads(json.dumps(fixture));bad['fx']['dailyAI']['ids']={'bad':'organize'}
    q=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce');q.route('https://**/*',lambda route:route.abort());q.goto(url);q.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[KEY,bad]);q.reload();q.click('[data-a=settings]');q.click('[data-a=fxOpen][data-id=Rpg]');assert q.locator('[data-a=fxMissionGenerate]').is_visible() and not q.locator('[data-a=fxMissionClaim]').count()
    q.click('[data-a=close]');assert q.locator('#bottom [data-id=home]').is_visible()
    print('MISSION_NATIVE_UI_OK refused save rolls back, rapid click claims once, GPS/camera denied, malformed legacy mission safe')
