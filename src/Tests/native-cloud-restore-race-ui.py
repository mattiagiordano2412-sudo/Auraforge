"""Simulate serialized native writes plus a slow iCloud-disable callback.
This is a WebKit-bridge analogue in Chromium, not an iCloud/device test.
"""
import json, os
from datetime import date
from pathlib import Path
from playwright.sync_api import sync_playwright
today=date.today().isoformat()
data=lambda name:{'schema':1,'name':name,'profile':{'name':name},'date':today,'onboardingCompleted':True,'targets':{'kcal':2100},'meals':[],'workoutArchive':[],'settings':{'reminders':False,'autoSteps':False,'locationConsent':False,'coachLocationConsent':False},'life':{'reminderPermissionAskedV211':True}}
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.route('https://**/*',lambda route:route.abort())
    p.add_init_script('window.__forgeState='+json.dumps(json.dumps(data('Before'))) + ';window.__forgeNativeExtras=true;window.restoreJSON='+json.dumps(json.dumps(data('Restored'))) + ';')
    p.add_init_script("""window.nativeEvents=[];window.disk=null;window.disablePending=false;window.__forgeUIQA=false;
    window.webkit={messageHandlers:{forge:{postMessage:m=>{
      nativeEvents.push({type:m.type,name:m.json?(JSON.parse(m.json)?.name??null):null});
      if(m.type==='save'||m.type==='cloudRestoreCommit'){window.disk=JSON.parse(m.json);return Promise.resolve(true);}
      if(m.type==='cloudRestore')return Promise.resolve(window.restoreJSON);
      if(m.type==='cloudDisable'){window.disablePending=true;return new Promise(resolve=>window.finishDisable=resolve);}
      if(m.type==='cloudStatus')return Promise.resolve({available:true,exists:true,auto:true});
      if(m.type==='axiosDiagnostics')return Promise.resolve({linked:false,credentialsSaved:false});
      if(m.type==='axiosRefresh')return Promise.resolve({status:'cancelled'});
      if(m.type==='backgroundGPSStatus')return Promise.resolve({enabled:false,granted:false,alerts:false});
      return Promise.resolve(true);
    }}}};""")
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.locator('[data-a=settings]').first.click()
    p.get_by_role('button',name='Backup iCloud',exact=True).click()
    p.once('dialog',lambda dialog:dialog.accept())
    p.get_by_role('button',name='Ripristina backup',exact=True).click()
    p.wait_for_function('window.disablePending')
    assert p.evaluate('disk.name')=='Restored'
    # Native application willResignActive invokes this same function while
    # cloudDisable is waiting for earlier iCloud operations to finish.
    p.evaluate('window.forgePersist()')
    p.wait_for_timeout(200)
    assert p.evaluate('disk.name')=='Restored','Background persist overwrote the confirmed native restore'
    assert not p.evaluate("nativeEvents.slice(nativeEvents.findIndex(e=>e.type==='cloudRestoreCommit')+1).some(e=>e.type==='save'&&e.name==='Before')")
    p.evaluate('finishDisable(true)')
    p.wait_for_function("document.querySelector('#toast').textContent.includes('Backup ripristinato')")
    assert p.evaluate('disk.name')=='Restored'
    assert not errors,errors
    browser.close()
    print('PASS native-bridge restore fence: background persistence while iCloud disable delayed cannot overwrite confirmed restore')
