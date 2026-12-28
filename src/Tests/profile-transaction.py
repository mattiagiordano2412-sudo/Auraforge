"""Synthetic browser + native bridge rejection tests for settings and weigh-in writes."""
import json,os
from pathlib import Path
from datetime import date
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
fixture={'schema':1,'name':'Previous','onboardingCompleted':True,'date':date.today().isoformat(),'meals':[],'targets':{'kcal':2100,'protein':140,'carbs':230,'fat':55},'profile':{'name':'Previous','age':24},'weight':68,'weightGoal':68,'waterTarget':2.5,'stepsTarget':8000,'settings':{'rest':90,'reminders':False,'autoSteps':False}}
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    for native in [False,True]:
        p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
        p.set_default_timeout(5000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
        if native:
            p.add_init_script('''window.__forgeState=JSON.stringify(%s);window.nativeSaved=JSON.parse(window.__forgeState);window.nativeCalls=[];window.rejectSave=false;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.nativeCalls.push(msg.type);if(msg.type==='save'){if(window.rejectSave)throw Error('fixture write rejected');window.nativeSaved=JSON.parse(msg.json);return true;}if(msg.type==='permissions')return {granted:true};if(msg.type==='notificationStatus')return {granted:true};if(msg.type==='axiosDiagnostics')return {linked:false,credentialsSaved:false};if(msg.type==='steps')return {steps:0};if(msg.type==='nativeGlassDock')return false;return true;}}}};'''%json.dumps(fixture))
        p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
        if not native:p.evaluate('([k,o])=>localStorage.setItem(k,JSON.stringify(o))',[KEY,fixture]);p.reload()
        def click(action,extra=''):p.locator(f'[data-a="{action}"]'+extra).first.click()
        def state():return p.evaluate('window.nativeSaved') if native else p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)
        def reject():
            if native:p.evaluate('window.rejectSave=true')
            else:p.evaluate("""k=>{window.originalSet=Storage.prototype.setItem;Storage.prototype.setItem=function(name,value){if(name===k)throw new DOMException('full','QuotaExceededError');return originalSet.call(this,name,value);}}""",KEY)
        def allow():
            if native:p.evaluate('window.rejectSave=false')
            else:p.evaluate('()=>{Storage.prototype.setItem=window.originalSet}')
        click('settings');p.locator('#profileName').fill('Revised');p.locator('#goalWeight').fill('77');p.locator('#waterTarget').fill('3.1');p.locator('#stepsTarget').fill('9000');p.locator('#settingRest').select_option('120')
        if native:p.locator('#forgeReminders').check();p.evaluate('window.nativeCalls=[]')
        reject();click('saveSettings');p.wait_for_function("document.querySelector('#toast').textContent.includes('Salvataggio non riuscito')")
        assert p.locator('#profileName').input_value()=='Revised' and state()['name']=='Previous' and state()['weightGoal']==68
        if native:assert 'permissions' not in p.evaluate('window.nativeCalls')
        allow();click('saveSettings');p.wait_for_function("!document.querySelector('#profileName')")
        saved=state();assert saved['name']==saved['profile']['name']=='Revised' and saved['weightGoal']==77 and saved['waterTarget']==3.1 and saved['stepsTarget']==9000 and saved['settings']['rest']==120,saved
        if native:p.wait_for_function("window.nativeCalls.includes('permissions')")
        # Profile modal closes only on confirmed writes; aborted weight must not leak via next successful save.
        click('tab','[data-id="progressi"]');click('weigh');p.locator('#newWeight').fill('74');reject();click('saveWeight');p.wait_for_function("document.querySelector('#toast').textContent.includes('Salvataggio non riuscito')")
        assert p.locator('#newWeight').input_value()=='74' and state()['weight']==68
        allow();click('saveWeight');p.wait_for_function("!document.querySelector('#newWeight')")
        after=state();assert after['weight']==after['profile']['weightKg']==74 and len(after['weights'])==1
        assert not errors,errors
        print('PROFILE_TRANSACTION_OK', 'mock-native' if native else 'browser-quota', 'draft retention, no pre-write permission request, confirmed settings and exactly one weigh-in')
        p.close()
