"""Run an offline first launch and a schema 1 upgrade in a fresh browser context."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

key='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(2500)
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    def click(a):
        p.locator(a).first.click()
    def state():
        return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',key)
    def snap(label):
        if os.getenv('SNAPS'):p.screenshot(path=os.path.join(os.environ['SNAPS'],label+'.png'))
    p.locator('#on-name').fill('Demo')
    p.locator('#on-age').fill('16')
    for i in range(6):
        click('[data-a=obNext]')
    assert state()['onboardingCompleted']
    assert 'kcal' not in p.locator('#screen .ring').inner_text()
    p.evaluate("""k=>localStorage.setItem(k,JSON.stringify({
      schema:1,name:'Demo',onboardingCompleted:true,profile:{name:'Demo',age:26},
      date:'2025-11-15',meals:[{name:'Pane',kcal:120}],targets:{kcal:2100},coins:901,
      archive:Array.from({length:105},(_,i)=>({date:'2025-10-10',meals:[]})),
      workoutArchive:Array.from({length:501},(_,i)=>({id:i,name:'Test '+i,localDate:'2025-10-10',setsLogged:[
       {exercise:'Panca piana',muscles:['Petto','Petto','Spalle'],weight:40,reps:10},
       {exercise:'Corsa',muscles:['Petto'],reps:10}]})),
      muscleLevels:{Petto:{xp:275,level:3}},photos:[{id:'fixture'}],baseXp:777,
      measurements:[{waist:79}],trainerMemories:['Demo'],customRoutines:[{name:'A'}]
    }))""",key)
    p.reload()
    data=state()
    assert len(data['archive'])==106 and len(data['workoutArchive'])==501 and data['aura']==901
    assert data['photos'][0]['id']=='fixture' and data['measurements'][0]['waist']==79 and data['customRoutines'][0]['name']=='A'
    assert data['baseXp']==777 and data['trainerMemories']
    click('[data-id=Heat]')
    snap('map')
    click('.muscle-region[data-id=Petto] path')
    assert '501 serie' in p.locator('.ranked-stage').inner_text()
    assert 'Livello 3' in p.locator('.muscle-detail').inner_text()
    assert 'Panca piana' in p.locator('.muscle-detail').inner_text()
    assert 'intero storico' in p.locator('.muscle-long-history').inner_text()
    assert '501' in p.locator('.muscle-long-bars').get_attribute('aria-label')
    snap('detail')
    click('[data-a=close]')
    click('[data-id=progressi]')
    snap('progress')
    click('[data-a=history]')
    assert p.locator('.sheet-body .card').count()==20
    click('[data-a=moreHistory]')
    assert p.locator('.sheet-body .card').count()==40
    click('[data-a=close]')
    for width,height in [(320,568),(393,852),(430,932)]:
        p.set_viewport_size(dict(width=width,height=height))
        for tab in ['allenamento','cibo','studio','trainer','home']:
            click('#bottom [data-id='+tab+']')
            assert p.locator('#screen').evaluate('e=>e.scrollWidth<=e.clientWidth+1'),(width,tab)
            if width==320:snap('small-'+tab)
    click('#bottom [data-id=cibo]')
    click('[data-a=describe]')
    click('[data-a=example]')
    click('[data-a=addMeal]')
    assert len(state()['meals'])==1
    p.reload()
    click('#bottom [data-id=cibo]')
    click('[data-a=editMeal]')
    click('[data-a=deleteMeal]')
    assert not state()['meals']
    click('[data-a=settings]')
    snap('settings')
    click('[data-a=close]')
    click('#bottom [data-id=home]')
    click('[data-id=missioni]')
    snap('missions')
    p.evaluate("k=>localStorage.setItem(k,'{bad')",key)
    p.reload()
    assert p.locator('.recovery').is_visible()
    assert p.evaluate('k=>localStorage.getItem(k)',key)=='{bad'
    assert not errors,errors
    print('PASS onboarding, legacy migration, 501 workouts, 106 food days, muscle detail, pagination, meal save/reload/delete, 3 widths, corrupt state')
