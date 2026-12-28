"""Synthetic offline regression: actual custom-day editor, strength records, muscle chart, local progress photos and meal photo/manual editing."""
import io,os
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3500); errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda route:route.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'QA',profile:{name:'QA',age:24,goal:'massa'},workoutArchive:[{id:'one',name:'Test',localDate:'2024-01-02',setsLogged:[{exercise:'Panca piana',muscles:['Petto','Spalle'],weight:100,reps:3}]},{id:'two',name:'Test',localDate:'2025-01-02',setsLogged:[{exercise:'Panca piana',muscles:['Petto','Spalle'],weight:60,reps:10}]}]}))''',KEY);p.reload()
    def ctrl(a,extra=''):return p.locator(f'[data-a="{a}"]'+extra).first
    def click(a,extra=''):ctrl(a,extra).click()
    def state(s=''):return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',KEY+s)
    def snap(name):
        if os.getenv('SNAPS'):p.screenshot(path=os.path.join(os.environ['SNAPS'],name+'.png'))
    def image(color):
        f=io.BytesIO();Image.new('RGB',(16,12),color).save(f,format='PNG');return {'name':'fixture.png','mimeType':'image/png','buffer':f.getvalue()}
    click('tab','[data-id="allenamento"]');click('gymMinutes','[data-n="45"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]')
    click('manualRoutine');p.locator('#manual-0-sets').fill('3');p.locator('#manual-0-reps').fill('8');p.locator('#manual-0-weight').fill('22.5');p.locator('#manual-0-rest').fill('60');click('saveManualRoutine')
    e=state()['gymPlan']['daysMap']['1']['ex'][0];assert (e['sets'],e['reps'],e['weight'],e['rest'])==(3,8,22.5,60)
    p.reload();click('tab','[data-id="allenamento"]');click('gymWeek');click('gymViewDay','[data-n="1"]');assert state()['gymPlan']['daysMap']['1']['ex'][0]==e
    click('manualRoutine');snap('manual-routine');click('close')
    click('tab','[data-id="home"]');click('tab','[data-id="progressi"]');click('fxOpen','[data-id="Records"]');snap('records');assert 'Panca piana' in p.inner_text('.sheet-body') and '100' in p.inner_text('.sheet-body') and '600' in p.inner_text('.sheet-body');click('close')
    click('fxOpen','[data-id="Heat"]');click('rankedMuscle','[data-id="Petto"]');snap('muscle-chart');assert '2 serie' in p.inner_text('.ranked-stage') and 'Panca piana' in p.inner_text('.muscle-detail');click('close')
    # Delay file processing: dismissing any pending upload must cancel both persistence and meal review.
    p.evaluate("""()=>{const read=FileReader.prototype.readAsDataURL;window.__qaOriginalRead=read;FileReader.prototype.readAsDataURL=function(f){setTimeout(()=>read.call(this,f),500)}}""")
    before=state();click('photoProgress');p.locator('#progressGallery').set_input_files(image('red'));click('close');p.wait_for_timeout(800)
    after=state();assert after['photos']==before['photos'] and after['baseXp']==before['baseXp'] and after['special']==before['special']
    click('tab','[data-id="cibo"]');click('photo');p.locator('#gallery').set_input_files(image('white'));click('close');p.wait_for_timeout(800);assert not p.locator('#mealName').is_visible() and not state()['meals']
    p.evaluate('()=>{FileReader.prototype.readAsDataURL=window.__qaOriginalRead}');click('tab','[data-id="home"]');click('tab','[data-id="progressi"]')
    click('photoProgress');p.locator('#progressGallery').set_input_files(image('red'));p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).photos.length===1",arg=KEY)
    first=state()['photos'][0];assert first['url'].startswith('data:image/jpeg;base64,')
    click('photoProgress');p.locator('#progressGallery').set_input_files(image('blue'));p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).photos.length===2",arg=KEY)
    assert state()['photos'][1]['url']!=first['url'];click('viewPhoto');assert p.locator('.sheet-body img').get_attribute('src')==state()['photos'][1]['url'];click('close');p.reload();assert len(state()['photos'])==2
    click('tab','[data-id="cibo"]');click('photo');p.locator('#gallery').set_input_files(image('white'));p.wait_for_function("document.querySelector('#mealName')!==null");p.wait_for_function("!document.querySelector('[data-a=addMeal]').disabled");assert not state()['meals']
    p.locator('#mealName').fill('Pasto QA');p.locator('#mealkcal').fill('450');p.locator('#mealprotein').fill('30');p.locator('#mealcarbs').fill('50');p.locator('#mealfat').fill('14');click('addMeal');p.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).meals.length===1",arg=KEY);meal=state()['meals'][0];assert meal['name']=='Pasto QA' and meal['kcal']==450 and meal['imageUrl'].startswith('data:image/jpeg;base64,')
    p.reload();click('tab','[data-id="cibo"]');click('editMeal');p.locator('#mealkcal').fill('475');click('updateMeal');assert state()['meals'][0]['kcal']==475;click('editMeal');click('deleteMeal');assert not state()['meals']
    assert not errors,errors
    print('FITNESS_EXTRA_UI_OK manual plan edit/reload, historical PR, muscle history chart, two real progress uploads/view/reload, offline meal photo manual save/edit/delete')
