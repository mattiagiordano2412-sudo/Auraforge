"""Mock iOS bridge: failed pending meal save, midnight rollover and native resume must not archive the rejected meal."""
import datetime,json,os
from pathlib import Path
from playwright.sync_api import sync_playwright
TODAY=datetime.date.today().isoformat();FIXTURE={'schema':1,'meals':[{'id':'prior','name':'Pasto confermato','kcal':100,'protein':5,'carbs':15,'fat':2}],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24,'goal':'massa'},'date':TODAY,'settings':{'liquidGlass':False,'autoSteps':True}}
for ACCEPT,IN_FLIGHT in ((False,False),(True,False),(False,True),(True,True)):
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
        p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
        p.set_default_timeout(5000);p.route('https://**/*',lambda route:route.abort());errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
        p.add_init_script('window.__forgeState='+json.dumps(json.dumps(FIXTURE))+''';window.saved=JSON.parse(window.__forgeState);window.nativeRequests=[];window.holdMeal=false;window.finishHeld=null;window.holdSteps=false;window.finishSteps=null;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeRequests.push(msg);switch(msg.type){case 'save':{const archive=JSON.parse(msg.json);if(window.holdMeal&&archive.meals?.some(x=>x.name==='Pasto QA')){window.holdMeal=false;const accepted=await new Promise(resolve=>window.finishHeld=resolve);if(accepted)window.saved=archive;return accepted;}window.saved=archive;return true;}case 'notificationStatus':case 'backgroundGPSStatus':case 'permissions':case 'locationPermission':case 'mediaPermission':return {granted:false,status:'denied',precise:false};case 'nativeGlassDock':return false;case 'cloudStatus':return {available:false};case 'axiosDiagnostics':return {linked:false,credentialsSaved:false};case 'steps':if(window.holdSteps){window.holdSteps=false;return await new Promise(resolve=>window.finishSteps=resolve);}return {steps:window.clockAdvanced?999:0};default:return true;}}}}};''')
        p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
        def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
        def click(a,extra=''):ctrl(a,extra).click()
        p.wait_for_timeout(300)
        if IN_FLIGHT:
            click('settings');p.evaluate('()=>{window.holdSteps=true}');click('forgeSyncSteps');p.wait_for_function("()=>typeof finishSteps==='function'");click('close')
        click('tab','[data-id="cibo"]');click('describe');click('example');p.locator('#mealName').fill('Pasto QA');p.locator('#mealkcal').fill('450');p.evaluate('()=>{window.holdMeal=true;window.nativeRequests=[]}');click('addMeal');p.wait_for_function('()=>typeof finishHeld===\'function\'')
        # Simulate the app returning to the foreground after midnight while the native write awaits its ACK.
        p.evaluate('''()=>{window.clockAdvanced=true;const NativeDate=window.Date,offset=86400000;window.Date=class extends NativeDate{constructor(...args){super(...(args.length?args:[NativeDate.now()+offset]))}static now(){return NativeDate.now()+offset}};window.forgeResume()}''')
        if IN_FLIGHT:p.evaluate('()=>{finishSteps({steps:777});window.finishSteps=null}')
        p.wait_for_timeout(300);p.evaluate('accepted=>{finishHeld(accepted);window.finishHeld=null}',ACCEPT);p.wait_for_timeout(1600)
        day=p.evaluate('()=>saved.date');archive=p.evaluate('()=>saved.archive.flatMap(d=>d.meals.map(m=>m.name))')
        assert day!=TODAY and archive.count('Pasto confermato')==1 and archive.count('Pasto QA')==int(ACCEPT), (day,archive)
        assert p.evaluate('()=>saved.steps')==999 and p.evaluate('()=>saved.weekStepCount')==0, p.evaluate('()=>[saved.steps,saved.weekStepCount,saved.weekly]');assert not errors,errors
        print('MIDNIGHT_STEPS_RESUME_UI_OK', 'accepted' if ACCEPT else 'rejected', 'meal rollover; confirmed prior meal preserved', 'in-flight steps' if IN_FLIGHT else 'resume triggers steps')
