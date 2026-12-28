"""Malformed legacy session must not be overwritten while its archive remains recoverable."""
import json,os
from pathlib import Path
from datetime import date
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
fixture={'schema':1,'name':'Previous','onboardingCompleted':True,'date':date.today().isoformat(),'meals':[],'targets':{'kcal':2100},'baseXp':1729,'workoutArchive':[{'routine':'Legacy','minutes':60,'setsLogged':[]}]}
broken=json.dumps({'ws':'rest','set':3,'futureUnknownField':{'recoveryNotes':'synthetic unfinished workout'}})
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(4000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.evaluate('([k,o,v])=>{localStorage.setItem(k,JSON.stringify(o));localStorage.setItem(k+"-session",v)}',[KEY,fixture,broken]);p.reload()
    p.wait_for_timeout(500)
    observed=p.evaluate('k=>localStorage.getItem(k+"-session")',KEY)
    assert observed==broken, f'Previously saved malformed session was overwritten: {observed}'
    assert p.locator('.recovery').is_visible()
    assert p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)==fixture
    p.reload();assert p.evaluate('k=>localStorage.getItem(k+"-session")',KEY)==broken
    # The explicit recovery export must contain the untouched raw session only, not silently delete it.
    with p.expect_download() as ev:p.get_by_text('Esporta sessione',exact=True).click()
    exported=json.loads(ev.value.path().read_text());assert exported['recoveredSessionRaw']==broken and exported['state']['baseXp']==fixture['baseXp'] and exported['state']['settings']['apiKey']==''
    assert p.evaluate('k=>localStorage.getItem(k+"-session")',KEY)==broken
    # Explicit continuation requires a confirmed copy before clearing the old session.
    def continue_recovery(action='accept'):
        p.once('dialog',lambda dialog:getattr(dialog,action)())
        p.locator('#continueRecovery').click()
    continue_recovery('dismiss');assert p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)==fixture
    p.evaluate("""k=>{window.originalSet=Storage.prototype.setItem;window.failState=true;window.failSession=true;Storage.prototype.setItem=function(name,value){if((name===k&&window.failState)||(name===k+'-session'&&window.failSession))throw new DOMException('full','QuotaExceededError');return originalSet.call(this,name,value);}}""",KEY)
    continue_recovery();p.wait_for_function("document.querySelector('#recoveryStatus').textContent.includes('Copia non salvata')")
    assert p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)==fixture and p.evaluate('k=>localStorage.getItem(k+"-session")',KEY)==broken
    p.evaluate('window.failState=false');continue_recovery();p.wait_for_function("document.querySelector('#recoveryStatus').textContent.includes('ma la sessione non è stata chiusa')")
    saved=p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)
    assert saved['recoveredWorkoutSessions'][0]['raw']==broken and saved['workoutArchive']==fixture['workoutArchive'] and saved['baseXp']==fixture['baseXp'] and p.evaluate('k=>localStorage.getItem(k+"-session")',KEY)==broken
    p.evaluate('window.failSession=false');continue_recovery();p.wait_for_function("!document.querySelector('.recovery')")
    p.wait_for_function('k=>localStorage.getItem(k+"-session")==="null"',arg=KEY)
    final=p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY);assert len(final['recoveredWorkoutSessions'])==1 and final['recoveredWorkoutSessions'][0]['raw']==broken and final['baseXp']==fixture['baseXp'] and final['workoutArchive']==fixture['workoutArchive']
    p.reload();assert not p.locator('.recovery').is_visible();assert p.evaluate('k=>JSON.parse(localStorage.getItem(k)).recoveredWorkoutSessions[0].raw',KEY)==broken
    assert not errors,errors
    p.close()
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.add_init_script('window.__forgeState='+json.dumps(json.dumps(fixture))+';window.__forgeSession='+json.dumps(broken)+';window.calls=[];window.nativeSaved=JSON.parse(window.__forgeState);window.nativeSession=window.__forgeSession;window.failSave=true;window.failClear=true;window.webkit={messageHandlers:{forge:{postMessage:async msg=>{window.calls.push(msg);if(msg.type==="save"){if(window.failSave)return false;window.nativeSaved=JSON.parse(msg.json);}if(msg.type==="session"){if(window.failClear)return false;window.nativeSession=msg.json;}return true;}}}};')
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    assert p.locator('.recovery').is_visible()
    p.wait_for_timeout(500)
    assert not p.evaluate('window.calls.some(x=>x.type===\"save\"||x.type===\"session\")')
    p.get_by_text('Esporta sessione',exact=True).click()
    exported=p.evaluate('JSON.parse(window.calls.find(x=>x.type===\"share\").json)')
    assert exported['recoveredSessionRaw']==broken and exported['state']['baseXp']==fixture['baseXp'] and exported['state']['settings']['apiKey']==''
    assert not p.evaluate('window.calls.some(x=>x.type===\"save\"||x.type===\"session\")')
    continue_recovery();p.wait_for_function("document.querySelector('#recoveryStatus').textContent.includes('Copia non salvata')")
    assert p.evaluate('window.calls.filter(x=>x.type==="session"||x.type==="reloadArchive").length')==0
    assert p.evaluate('window.nativeSaved')==fixture and p.evaluate('window.nativeSession')==broken
    p.evaluate('window.failSave=false');continue_recovery();p.wait_for_function("document.querySelector('#recoveryStatus').textContent.includes('ma la sessione non è stata chiusa')")
    assert p.evaluate('window.nativeSaved.recoveredWorkoutSessions[0].raw')==broken and p.evaluate('window.nativeSession')==broken
    assert not p.evaluate('window.calls.some(x=>x.type==="reloadArchive")')
    p.evaluate('window.failClear=false');continue_recovery();p.wait_for_function('window.calls.some(x=>x.type==="reloadArchive")')
    final=p.evaluate('window.nativeSaved');assert final['baseXp']==fixture['baseXp'] and final['workoutArchive']==fixture['workoutArchive'] and len(final['recoveredWorkoutSessions'])==1 and final['recoveredWorkoutSessions'][0]['raw']==broken
    assert p.evaluate('window.nativeSession')=='null' and p.evaluate('window.calls.slice(-3).map(x=>x.type)')==['save','session','reloadArchive']
    print('SESSION_CORRUPTION_UI_OK malformed session preserved, export, rejected save/clear, successful two-phase recovery and native reload ordering')
