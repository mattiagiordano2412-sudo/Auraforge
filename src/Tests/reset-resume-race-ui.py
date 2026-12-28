"""Simulate serialized native writes: a background resume cannot resurrect a just-erased archive."""
import datetime,json,os
from pathlib import Path
from playwright.sync_api import sync_playwright
TODAY=datetime.date.today().isoformat()
FIXTURE={'schema':1,'targets':{'kcal':2100},'meals':[{'id':'prior','name':'Private meal fixture','kcal':100,'protein':5,'carbs':15,'fat':2}],'onboardingCompleted':True,'name':'Previous QA','profile':{'name':'Previous QA','age':24,'goal':'massa'},'date':TODAY,'workoutArchive':[{'id':'prior','localDate':TODAY,'setsLogged':[]}],'settings':{'autoSteps':False,'liquidGlass':False,'apiKey':''}}
for ACCEPT in (False,True):
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
        p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
        p.set_default_timeout(5000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
        p.add_init_script('window.__forgeState='+json.dumps(json.dumps(FIXTURE))+''';window.saved=JSON.parse(window.__forgeState);window.nativeRequests=[];window.holdReset=false;window.finishReset=null;window.queue=Promise.resolve();window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeRequests.push(msg);switch(msg.type){case 'save':{const archive=JSON.parse(msg.json);const job=window.queue.then(async()=>{if(window.holdReset&&archive.onboardingCompleted===false){window.holdReset=false;const accepted=await new Promise(resolve=>window.finishReset=resolve);if(!accepted)return false;}window.saved=archive;return true;});window.queue=job;return job;}case 'notificationStatus':case 'backgroundGPSStatus':case 'permissions':case 'locationPermission':case 'mediaPermission':return {granted:false,status:'denied',precise:false};case 'nativeGlassDock':return false;case 'cloudStatus':return {available:false};case 'axiosDiagnostics':return {linked:false,credentialsSaved:false};case 'steps':return {steps:0};default:return true;}}}}};''')
        p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
        def click(a):p.locator('[data-a="'+a+'"]').first.click()
        p.wait_for_timeout(300)
        click('settings');click('resetConfirm')
        p.evaluate('()=>{window.holdReset=true;window.nativeRequests=[]}')
        click('reset')
        p.wait_for_function("()=>typeof finishReset==='function'")
        p.evaluate('()=>window.forgeResume()')
        p.wait_for_timeout(1400)
        # A previous ordinary save may finish just before the reset click. Only
        # writes queued after the transaction's reset write can resurrect it.
        saves=p.evaluate("()=>nativeRequests.filter(m=>m.type==='save').map(m=>JSON.parse(m.json).onboardingCompleted)")
        assert False in saves and saves[saves.index(False):]==[False], ('Old-state save sent during reset',saves)
        p.evaluate('accepted=>finishReset(accepted)', ACCEPT)
        p.wait_for_timeout(1000)
        assert p.evaluate('()=>saved.onboardingCompleted===false&&saved.workoutArchive.length===0&&saved.meals.length===0') if ACCEPT else p.evaluate('()=>saved.onboardingCompleted===true&&saved.workoutArchive.length===1&&saved.meals.length===1'),p.evaluate('()=>[saved.onboardingCompleted,saved.name,saved.workoutArchive.length,saved.meals.length]')
        assert not errors,errors
        print('RESET_RESUME_RACE_UI_OK', 'accepted' if ACCEPT else 'rejected')
