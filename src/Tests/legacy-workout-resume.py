"""Schema 1 upgrade from 2.2.8 legacy save format and stale completed session, plus distinct duplicate-looking workout."""
import os,time,json,copy
from datetime import datetime
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(5000);errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    now=datetime.now().astimezone();day=now.date().isoformat();started=int(time.time()*1000)-120000
    logs=[{'exercise':'Panca piana','reps':8,'weight':40,'timed':False,'muscles':['Petto','Tricipiti']}]
    summary={'routine':'Legacy test','minutes':2,'sets':1,'volume':320,'calories':10,'muscleXp':{'Petto':3,'Tricipiti':3},'feedback':[],'notes':''}
    # 2.2.8 saved the summary+savedAt+localDate+setsLogged, but no id/sessionStarted.
    legacy={**summary,'savedAt':now.isoformat(),'localDate':day,'setsLogged':logs}
    session={'ws':'done','ex':0,'set':1,'reps':8,'kg':40,'restBase':90,'restEnd':0,'restRemaining':90,'restPaused':False,'pending':None,'logs':logs,'started':started,'summary':summary,'feedback':[],'feedbackNotes':'','sessionRoutine':{'name':'Legacy test','ex':[{'name':'Panca piana','sets':1,'reps':8,'weight':40,'rest':90,'icon':'bench'}]}}
    old={'schema':1,'name':'Legacy','date':day,'onboardingCompleted':True,'meals':[],'targets':{'kcal':2100},'profile':{'age':28,'weightKg':71},'workoutDone':True,'workoutSummary':legacy,'workoutArchive':[legacy],'baseXp':1243,'aura':219,'muscleLevels':{'Petto':{'xp':253,'level':3},'Tricipiti':{'xp':113,'level':2}},'weights':[{'date':day,'id':'old-weight','weight':71}],'photos':[{'date':day,'id':'old-image','url':'data:image/png;base64,abc'}],'measurements':[{'date':day,'waist':78}],'rewarded':['daily:'+day+':workout']}
    def inject(state,transient):
        p.evaluate('([k,o,v])=>{localStorage.setItem(k,JSON.stringify(o));localStorage.setItem(k+"-session",JSON.stringify(v))}',[KEY,state,transient]);p.reload()
    def state():return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)
    def save():
        p.locator('[data-a=saveWorkout]').first.click()
        p.wait_for_function('k=>JSON.parse(localStorage.getItem(k+"-session"))===null',arg=KEY)
    inject(old,session)
    save();restored=state()
    assert len(restored['workoutArchive'])==1,(restored['workoutArchive'],restored['baseXp'])
    assert restored['baseXp']==old['baseXp'] and restored['aura']==old['aura']
    for key in ['photos','weights','measurements']:assert restored[key]==old[key]
    assert restored['muscleLevels']['Petto']==old['muscleLevels']['Petto']
    # Same exact work performed as a distinct later session must count independently.
    later=copy.deepcopy(session);later['started']=int(time.time()*1000)+1000
    inject(restored,later);save();distinct=state();assert len(distinct['workoutArchive'])==2 and distinct['baseXp']>restored['baseXp']
    p.reload();assert state()['workoutArchive']==distinct['workoutArchive']
    # 2.3.5 used stable session id; an already committed stale session must not duplicate.
    inject(distinct,later);save();assert len(state()['workoutArchive'])==2 and state()['baseXp']==distinct['baseXp']
    assert not errors,errors
    print('LEGACY_WORKOUT_RESUME_OK 2.2.8 and 2.3.5 stale completed sessions idempotent, distinct identical workout retained, XP/photos/measurements/reload preserved')
