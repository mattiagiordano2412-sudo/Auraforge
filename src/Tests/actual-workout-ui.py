from pathlib import Path
import json, os
from datetime import datetime, timedelta, timezone
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
url=(Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri()
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(5000);errors=[];p.on('pageerror',lambda e:errors.append(str(e)))
    reply=[{'edits':[],'added':[],'extraMinutes':0}];requests=[]
    def response(route):
        requests.append(route.request.post_data_json)
        route.fulfill(json={'choices':[{'finish_reason':'stop','message':{'content':json.dumps(reply[0])}}]})
    p.route('https://api.groq.com/**',response)
    p.goto(url)
    p.evaluate('k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:"QA",profile:{name:"QA",age:24,goal:"massa"},settings:{apiKey:"gsk_fixture"}}))',KEY)
    p.reload()
    def state(s=''):return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY+s)
    def ctrl(a,extra=''):return p.locator('[data-a='+a+']'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    click('tab','[data-id=allenamento]');click('gymMinutes','[data-n="45"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]');click('startWorkout')
    click('doneSet')
    if ctrl('skipRest').is_visible(): click('skipRest')
    click('doneSet')
    if ctrl('skipRest').is_visible(): click('skipRest')
    click('exitWorkout');click('finishEarly');p.wait_for_function("!document.querySelector('#screen').inert && !document.querySelector('.sheet')");p.wait_for_timeout(200)
    original=state('-session')['logs'];assert len(original)==2 and original[0]['exercise']==original[1]['exercise'],original
    name=original[0]['exercise'];value=original[1]['reps']+1
    note=f'Ultima serie di {name}: {value} ripetizioni'
    # unsolicited edit cannot change first row, and malformed/invented numeric value rejected
    reply[0]={'edits':[{'index':0,'reps':value}],'added':[]}
    def settext(selector,text):
        field=p.locator(selector);field.fill(text)
        if field.input_value()!=text:field.evaluate('(e,text)=>{e.value=text;e.dispatchEvent(new Event("input",{bubbles:true}));}',text)
        assert field.input_value()==text
    settext('#recap-change',note);click('recapChange')
    p.get_by_text('La proposta riguarda una serie',exact=False).wait_for()
    assert state('-session')['logs']==original
    reply[0]={'edits':[{'index':1,'reps':value+3}],'added':[]}
    settext('#recap-change',note);click('recapChange')
    p.get_by_text('Ripetizioni o durata non dichiarate',exact=False).wait_for()
    assert state('-session')['logs']==original
    reply[0]={'edits':[{'index':1,'reps':value}],'added':[]}
    settext('#recap-change',note);click('recapChange')
    p.locator('dialog').wait_for()
    assert str(value)+' rip.' in p.locator('dialog').inner_text() and state('-session')['logs']==original
    p.locator('dialog button').first.click();p.get_by_text('Proposta annullata',exact=False).wait_for()
    assert state('-session')['logs']==original
    settext('#recap-change',note);click('recapChange');p.locator('dialog button').last.click()
    p.get_by_text('Riepilogo corretto',exact=False).wait_for()
    changed=state('-session')['logs'];assert changed[0]==original[0] and changed[1]['reps']==value
    assert not state()['workoutArchive']
    p.reload();ctrl('recapUndo').wait_for();click('recapUndo')
    assert state('-session')['logs']==original
    # Feedback gives exact visible diff; confirmation saves a single real corrected workout.
    click('feedback');settext('#feedback-notes',note);click('saveFeedback')
    ctrl('confirmFeedback').wait_for()
    assert str(value)+' rip.' in p.inner_text('#screen') and state('-session')['logs']==original
    click('confirmFeedback')
    p.wait_for_function('k=>JSON.parse(localStorage.getItem(k)).workoutArchive.length===1',arg=KEY)
    saved=state();assert saved['workoutArchive'][0]['setsLogged'][0]==original[0]
    assert saved['workoutArchive'][0]['setsLogged'][1]['reps']==value
    # Sunday review: same focus preserves exact custom plan instead of regenerating.
    tomorrow=datetime.now(timezone.utc);sunday=tomorrow+timedelta(days=(6-tomorrow.weekday())%7);sunday=sunday.replace(hour=12,minute=0,second=0,microsecond=0)
    p.clock.set_fixed_time(sunday)
    p.reload()
    before=state()['gymPlan'];reply[0]={'focus':before['focus'],'comment':'Mantieni la scheda attuale.'}
    ctrl('weeklyCheck').wait_for();click('weeklyCheck');settext('#week-note-short','Nessuna difficoltà');click('reviewWeek')
    ctrl('prepareWeekPlan').wait_for();click('prepareWeekPlan')
    assert 'nessuna modifica finché non salvi' in p.inner_text('.sheet-body') and '×' in p.inner_text('.sheet-body')
    assert not state().get('nextWeekPlan')
    click('applyWeeklyPlan')
    p.wait_for_function('k=>!!JSON.parse(localStorage.getItem(k)).nextWeekPlan',arg=KEY)
    scheduled=state()['nextWeekPlan'];assert scheduled['plan']==before and state()['gymPlan']==before
    assert scheduled['baseline'] and scheduled['profile']
    assert errors==[],errors
    browser.close();print('ACTUAL_WORKOUT_UI_OK invalid/unsolicited, review/cancel/accept, restart undo, feedback confirm, exact custom weekly plan')
