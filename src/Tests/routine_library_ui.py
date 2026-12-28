"""Workout library: explicit save, rename, cancel/apply and delete without changing history."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3500); errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
    p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'QA',profile:{name:'QA',age:24,goal:'massa'},workoutArchive:[{id:'one',name:'Test',localDate:'2024-01-02',setsLogged:[{exercise:'Panca piana',muscles:['Petto','Spalle'],weight:100,reps:3}]}]}))''',KEY);p.reload()
    def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    def state():return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY)
    def wait(expr):p.wait_for_function(expr,arg=KEY)
    original_archive=state()['workoutArchive']
    click('tab','[data-id="allenamento"]');click('routineLibrary');assert 'Nessuna scheda salvata' in p.inner_text('.sheet-body');click('close')
    click('gymMinutes','[data-n="45"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]')
    original=state()['gymPlan'];click('manualRoutine');p.locator('#manual-0-sets').fill('2.5');click('saveManualRoutine');assert ctrl('saveManualRoutine').is_visible() and state()['gymPlan']==original
    p.locator('#manual-0-sets').fill('3');p.locator('#manual-0-reps').fill('');click('saveManualRoutine');assert ctrl('saveManualRoutine').is_visible() and state()['gymPlan']==original
    p.locator('#manual-0-reps').fill('8');p.locator('#manual-0-weight').fill('22.5');p.locator('#manual-0-rest').fill('60');click('saveManualRoutine')
    wait("k=>JSON.parse(localStorage.getItem(k)).gymPlan.daysMap['1'].ex[0].weight===22.5")
    edited=state()['gymPlan'];e=edited['daysMap']['1']['ex'][0];assert (e['sets'],e['reps'],e['weight'],e['rest'])==(3,8,22.5,60)
    click('routineLibrary');p.locator('#routineTemplateName').fill('Copia QA');click('routineSaveTemplate');wait("k=>JSON.parse(localStorage.getItem(k)).customRoutines.length===1");ctrl('routineTemplateOpen').wait_for();assert state()['gymPlan']==edited
    click('routineTemplateOpen');p.locator('#routineRename').fill('Seduta rinominata');click('routineRenameTemplate');wait("k=>JSON.parse(localStorage.getItem(k)).customRoutines[0].name==='Seduta rinominata'");assert state()['customRoutines'][0]['ex']==edited['daysMap']['1']['ex']
    target=str(next(d for d in edited['days'] if str(d)!='1'));p.locator('#routineApplyDay').select_option(target);p.once('dialog',lambda dialog:dialog.dismiss());click('routineApplyTemplate');assert state()['gymPlan']==edited
    p.once('dialog',lambda dialog:dialog.accept());click('routineApplyTemplate');wait(f"k=>JSON.parse(localStorage.getItem(k)).gymPlan.daysMap['{target}'].name==='Seduta rinominata'")
    applied=state()['gymPlan'];assert applied['daysMap'][target]['ex']==edited['daysMap']['1']['ex'];assert all(applied['daysMap'][d]==value for d,value in edited['daysMap'].items() if d!=target)
    p.reload();assert state()['gymPlan']==applied and state()['customRoutines'][0]['name']=='Seduta rinominata';click('tab','[data-id="allenamento"]');click('routineLibrary');click('routineTemplateOpen')
    p.once('dialog',lambda dialog:dialog.dismiss());click('routineDeleteTemplate');assert state()['customRoutines']
    p.once('dialog',lambda dialog:dialog.accept());click('routineDeleteTemplate');wait('k=>JSON.parse(localStorage.getItem(k)).customRoutines.length===0');p.reload();assert not state()['customRoutines'] and state()['gymPlan']==applied and state()['workoutArchive']==original_archive
    assert not errors,errors
    print('ROUTINE_LIBRARY_UI_OK manual invalid atomic, valid edit, saved copy, rename, canceled and applied selection, delete keeps plan/archive, persistence')
