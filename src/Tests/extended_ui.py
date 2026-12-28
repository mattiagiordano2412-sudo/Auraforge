"""QA: personal calendar, search, RPG mission, settings, diagnostics and offline navigation."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(2500)
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'QA',profile:{name:'QA',age:24}}))''',KEY)
    p.reload()
    def ctrl(a,extra=''): return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''): ctrl(a,extra).click()
    def state():return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)
    def snap(name):
        if os.getenv('SNAPS'):p.screenshot(path=os.path.join(os.environ['SNAPS'],name+'.png'))
    def settings():click('settings')
    settings();click('fxOpen','[data-id="Calendar"]'); date=p.locator('#fxDate').input_value()
    assert 'Nessun impegno' in p.inner_text('.sheet-body')
    p.locator('#fxEvent').fill('Visita QA');p.locator('#fxTime').fill('14:15');click('fxEventAdd');
    assert len(state()['fx']['events'])==1 and state()['fx']['events'][0]['title']=='Visita QA' and state()['fx']['events'][0]['createdOn']==date
    snap('calendar');click('close');settings();click('fxOpen','[data-id="Search"]');p.locator('#fxSearchInput').fill('Visita QA');click('fxSearchGo')
    assert 'Visita QA' in p.inner_text('.sheet-body') and len(state()['fx']['events'])==1
    p.reload();settings();click('fxOpen','[data-id="Calendar"]');assert 'Visita QA' in p.inner_text('.sheet-body')
    p.once('dialog',lambda dialog:dialog.dismiss());click('fxCalendarItem');assert len(state()['fx']['events'])==1
    p.once('dialog',lambda dialog:dialog.accept());click('fxCalendarItem');assert not state()['fx']['events']
    click('close');settings();click('fxOpen','[data-id="Rpg"]'); snap('rpg');click('fxMissionGenerate');p.wait_for_function("!document.querySelector('[data-a=fxMissionGenerate]').disabled");assert not state()['fx'].get('dailyAI')
    click('close');settings();click('ios217Open');click('ios217Test','[data-id="bridge"]');assert 'Disponibile solo nell’app iOS' in p.inner_text('.sheet-body');snap('diagnostics-offline');click('ios217Test','[data-id="motion"]');p.wait_for_function("!document.querySelector('[data-a=ios217Test]').disabled");assert 'Animazioni ridotte' in p.inner_text('.sheet-body') or 'Campione locale' in p.inner_text('.sheet-body')
    click('close');settings();p.locator('#profileName').fill('QA revised');p.locator('#goalWeight').fill('70');p.locator('#waterTarget').fill('2.5');p.locator('#stepsTarget').fill('8000');p.locator('#settingRest').select_option('120');p.locator('#settingTone').select_option('tecnico');click('saveSettings');p.reload();v=state();assert (v['name'],v['weightGoal'],v['waterTarget'],v['stepsTarget'],v['settings']['rest'],v['settings']['tone'])==('QA revised',70,2.5,8000,120,'tecnico')
    settings();assert p.locator('#targetprotein').get_attribute('readonly') is not None and 'macronutrienti sono calcolati automaticamente' in p.inner_text('.sheet-body')
    p.locator('#profileName').fill('Should not save');p.locator('#goalWeight').fill('-10');click('saveSettings');assert p.locator('#goalWeight').is_visible() and state()['name']=='QA revised' and state()['weightGoal']==70
    p.locator('#goalWeight').fill('70');p.locator('#waterTarget').fill('999');click('saveSettings');assert p.locator('#waterTarget').is_visible() and state()['waterTarget']==2.5
    p.locator('#waterTarget').fill('2.5');p.locator('#stepsTarget').fill('8000.5');click('saveSettings');assert p.locator('#stepsTarget').is_visible() and state()['stepsTarget']==8000
    click('close');p.reload();assert state()['weightGoal']==70 and state()['waterTarget']==2.5 and state()['stepsTarget']==8000
    settings();click('fxOpen','[data-id="Records"]');assert 'Nessun record disponibile' in p.inner_text('.sheet-body');click('close');click('tab','[data-id="home"]');click('tab','[data-id="missioni"]');snap('missions');assert not errors,errors
    print('EXTENDED_UI_OK calendar create/search/reload/cancel/delete, AI mission offline, bridge and motion diagnostics, profile/settings persistence, empty records, missions')
