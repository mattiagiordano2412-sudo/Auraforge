"""Mock iOS bridge: rejected pending routine save must not leak into concurrent settings/background writes."""
import datetime,json,os
from pathlib import Path
from playwright.sync_api import sync_playwright
TODAY=datetime.date.today().isoformat()
FIXTURE={'schema':1,'meals':[],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24,'goal':'massa'},'date':TODAY,'settings':{'liquidGlass':False}}
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3500);p.route('https://**/*',lambda route:route.abort());errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
    p.add_init_script('window.__forgeState='+json.dumps(json.dumps(FIXTURE))+''';window.saved=JSON.parse(window.__forgeState);window.nativeRequests=[];window.holdTemplate=false;window.finishHeld=null;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeRequests.push(msg);switch(msg.type){case 'save':{const archive=JSON.parse(msg.json);if(window.holdTemplate&&archive.customRoutines?.some(x=>x.name==='QA Pending')){window.holdTemplate=false;return await new Promise(resolve=>window.finishHeld=resolve);}window.saved=archive;return true;}case 'notificationStatus':case 'backgroundGPSStatus':case 'permissions':case 'locationPermission':case 'mediaPermission':return {granted:false,status:'denied',precise:false};case 'nativeGlassDock':return false;case 'cloudStatus':return {available:false};case 'axiosDiagnostics':return {linked:false,credentialsSaved:false};case 'steps':return {steps:0};default:return true;}}}}};''')
    p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
    def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    click('tab','[data-id="allenamento"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]');p.wait_for_timeout(300)
    click('routineLibrary');p.fill('#routineTemplateName','QA Pending');p.evaluate('()=>{window.holdTemplate=true;window.nativeRequests=[]}');click('routineSaveTemplate');p.wait_for_function('()=>typeof finishHeld===\'function\'')
    # Closing/navigating is allowed while the pending transaction refuses to resolve.
    click('close');click('tab','[data-id="home"]');assert p.locator('#screen').get_attribute('data-view')=='home'
    # Settings might be unavailable, or accessible but unable to save while a transaction is pending.
    click('settings');p.wait_for_timeout(100)
    if p.locator('#profileName').is_visible():
        field=p.locator('#profileName');save=ctrl('saveSettings')
        if field.is_enabled() and not field.get_attribute('readonly'):field.fill('QA Concurrent')
        if save.is_visible() and save.is_enabled():save.click()
    p.wait_for_timeout(200)
    before=p.evaluate('()=>({templates:saved.customRoutines?.length||0,name:saved.name,writes:nativeRequests.filter(m=>m.type===\'save\'&&JSON.parse(m.json).customRoutines?.some(x=>x.name===\'QA Pending\')).length})')
    assert before=={'templates':0,'name':'QA','writes':1},f'Concurrent pending write leaked: {before}'
    # The acknowledged failure must roll back, and must not reopen the library from Home/settings.
    p.evaluate('()=>{finishHeld(false);window.finishHeld=null}')
    p.wait_for_function("document.querySelector('#toast').textContent.includes('Modifica non salvata')")
    assert p.locator('#screen').get_attribute('data-view')=='home' and not p.locator('#routineTemplateName').is_visible()
    if not p.locator('#profileName').is_visible():click('settings')
    p.fill('#profileName','QA after ACK');click('saveSettings');p.wait_for_function("()=>saved.name==='QA after ACK'")
    assert not p.evaluate('()=>saved.customRoutines?.length')
    click('tab','[data-id="allenamento"]');click('routineLibrary');assert 'QA Pending' not in p.inner_text('.sheet-body') and 'Nessuna scheda salvata' in p.inner_text('.sheet-body')
    assert not errors,errors
    print('CONFIRMED_SAVE_RACE_UI_OK pending refusal isolated; close/navigation work; no leakage; settings save after ACK works')
