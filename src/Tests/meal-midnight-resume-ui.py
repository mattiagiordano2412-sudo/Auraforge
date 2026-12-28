"""Mock iOS bridge: failed pending meal save, midnight rollover and native resume must not archive the rejected meal."""
import datetime,json,os
from pathlib import Path
from playwright.sync_api import sync_playwright
TODAY=datetime.date.today().isoformat();FIXTURE={'schema':1,'meals':[{'id':'prior','name':'Pasto confermato','kcal':100,'protein':5,'carbs':15,'fat':2}],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24,'goal':'massa'},'date':TODAY,'settings':{'liquidGlass':False}}
for ACCEPT in (False,True):
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
        p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
        p.set_default_timeout(5000);p.route('https://**/*',lambda route:route.abort());errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
        p.add_init_script('window.__forgeState='+json.dumps(json.dumps(FIXTURE))+''';window.saved=JSON.parse(window.__forgeState);window.nativeRequests=[];window.holdMeal=false;window.finishHeld=null;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeRequests.push(msg);switch(msg.type){case 'save':{const archive=JSON.parse(msg.json);if(window.holdMeal&&archive.meals?.some(x=>x.name==='Pasto QA')){window.holdMeal=false;const accepted=await new Promise(resolve=>window.finishHeld=resolve);if(accepted)window.saved=archive;return accepted;}window.saved=archive;return true;}case 'notificationStatus':case 'backgroundGPSStatus':case 'permissions':case 'locationPermission':case 'mediaPermission':return {granted:false,status:'denied',precise:false};case 'nativeGlassDock':return false;case 'cloudStatus':return {available:false};case 'axiosDiagnostics':return {linked:false,credentialsSaved:false};case 'steps':return {steps:0};default:return true;}}}}};''')
        p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
        def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
        def click(a,extra=''):ctrl(a,extra).click()
        click('tab','[data-id="cibo"]');click('describe');click('example');p.locator('#mealName').fill('Pasto QA');p.locator('#mealkcal').fill('450');p.evaluate('()=>{window.holdMeal=true;window.nativeRequests=[]}');click('addMeal');p.wait_for_function('()=>typeof finishHeld===\'function\'')
        # Simulate the app returning to the foreground after midnight while the native write awaits its ACK.
        p.evaluate('''()=>{const NativeDate=window.Date,offset=86400000;window.Date=class extends NativeDate{constructor(...args){super(...(args.length?args:[NativeDate.now()+offset]))}static now(){return NativeDate.now()+offset}};window.forgeResume()}''')
        p.evaluate('accepted=>{finishHeld(accepted);window.finishHeld=null}',ACCEPT);p.wait_for_timeout(1600)
        day=p.evaluate('()=>saved.date');archive=p.evaluate('()=>saved.archive.flatMap(d=>d.meals.map(m=>m.name))')
        assert day!=TODAY and archive.count('Pasto confermato')==1 and archive.count('Pasto QA')==int(ACCEPT), (day,archive)
        assert not errors,errors
        print('MEAL_MIDNIGHT_RESUME_UI_OK', 'accepted' if ACCEPT else 'rejected', 'meal rollover; confirmed prior meal preserved')
