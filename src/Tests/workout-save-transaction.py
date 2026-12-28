"""Workout recovery: machine substitution, paused rest, reload, partial workout, one archive entry."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(2500);errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'QA',profile:{name:'QA',age:24,goal:"massa"}}))''',KEY);p.reload()
    def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    def state(s=''):return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY+s)
    click('tab','[data-id="allenamento"]');click('gymMinutes','[data-n="45"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]');plan=state()['gymPlan'];click('startWorkout')
    # First exercise may permit substitution; skip if there is no compatible alternative.
    if ctrl('fxOpen','[data-id="Replace"]').is_visible():
        click('fxOpen','[data-id="Replace"]')
        if ctrl('fxSub').is_visible():
            previous=state('-session')['sessionRoutine']['ex'][0]['name'];click('fxSub');new=state('-session')['sessionRoutine']['ex'][0]['name'];assert previous!=new
        else:click('close')
    click('doneSet');click('pauseRest');before=state('-session');assert before['ws']=='rest' and before['restPaused'] and len(before['logs'])==1
    p.reload();p.wait_for_function("document.querySelector('[data-a=skipRest]')!==null");after=state('-session');assert after['restPaused'] and after['logs']==before['logs'] and after['restRemaining']==before['restRemaining']
    click('skipRest');assert len(state('-session')['logs'])==1
    click('exitWorkout');click('finishEarly')
    previous=state();snapshot=state('-session')
    p.evaluate("""k=>{window.originalSet=Storage.prototype.setItem;Storage.prototype.setItem=function(name,value){if(name===k)throw new DOMException('full','QuotaExceededError');return originalSet.call(this,name,value);}}""",KEY)
    click('saveWorkout')
    p.wait_for_function("/Salvataggio non riuscito|Memoria locale piena/.test(document.querySelector('#toast').textContent)")
    assert state()==previous and state('-session')['ws']==snapshot['ws'] and ctrl('saveWorkout').is_visible()
    p.evaluate('()=>{Storage.prototype.setItem=window.originalSet}')
    click('saveWorkout');p.wait_for_function('k=>JSON.parse(localStorage.getItem(k)).workoutArchive.length===1',arg=KEY)
    saved=state();assert len(saved['workoutArchive'][0]['setsLogged'])==1 and saved['gymPlan']==plan
    assert saved['baseXp']==previous['baseXp']+103, (previous['baseXp'],saved['baseXp'])
    assert saved['rewarded'].count('daily:'+saved['date']+':workout')==1
    p.reload();assert state()['workoutArchive']==saved['workoutArchive'] and state()['baseXp']==saved['baseXp'] and not errors,errors
    print('WORKOUT_SAVE_TRANSACTION_OK failed save preserves session and XP; retry saves once with mission reward')
