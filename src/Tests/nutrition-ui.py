from pathlib import Path
import base64, json, os
from datetime import datetime, timedelta, timezone
from playwright.sync_api import sync_playwright
url = (Path(__file__).resolve().parents[1] / "App/Web/index.html").as_uri()
key='fitness_rpg_pwa_v2_fixed'
# 1x1 transparent PNG, used only with local browser and intercepted provider.
png=base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jX1cAAAAASUVORK5CYII=')
model={'is_food':True,'dish_name':'Riso QA','items':[{'name':'riso bianco cotto','grams':80,'per100':{'kcal':130,'protein':2.69,'carbs':28.17,'fat':.28}}],'clarification_question':'Conferma i grammi'}
def response(result=model):
    return {'choices':[{'finish_reason':'stop','message':{'content':json.dumps(result)}}]}
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'),args=['--no-sandbox'])
    p=browser.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.set_default_timeout(5000)
    errors=[]; requests=[]; pending=[]; mode=['ok']
    p.on('pageerror',lambda e: errors.append(str(e)))
    def provider(route):
        requests.append(route.request.post_data_json)
        if mode[0]=='late':pending.append(route)
        elif mode[0]=='401':route.fulfill(status=401,json={'error':{'message':'fixture-secret'}})
        elif mode[0]=='nonfood':route.fulfill(json=response({'is_food':False,'items':[]}))
        else:route.fulfill(json=response())
    p.route('https://api.groq.com/**',provider)
    p.goto(url)
    p.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[key,dict(schema=1,onboardingCompleted=True,targets=dict(kcal=2100),profile=dict(age=24),settings=dict(apiKey='gsk_fixture'),meals=[])])
    p.reload();p.click('#bottom [data-id=cibo]')
    def state():return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',key)
    def click(name):p.locator('[data-a='+name+']').first.click()
    def photo():
        click('photo');p.locator('#gallery').set_input_files({'name':'test.png','mimeType':'image/png','buffer':png})
        p.locator('[data-a=retryPhotoAI]').wait_for()
    def fill(name,kcal,protein,carbs,fat):
        for k,v in zip(['Name','kcal','protein','carbs','fat'],[name,kcal,protein,carbs,fat]):p.locator('#meal'+k).fill(str(v))
    photo()
    assert requests==[],'Photo upload without consent made network call'
    click('retryPhotoAI');p.locator('[data-portion]').wait_for()
    assert len(requests)==1 and requests[0]['messages'][-1]['content'][1]['type']=='image_url'
    p.locator('[data-portion]').fill('100')
    assert p.locator('#mealkcal').input_value()=='130'
    click('addMeal');p.locator('#mealName').wait_for(state='detached')
    first=state()['meals'][0]
    assert first['kcal']==130 and first['estimated'] and first['items'][0]['grams']==100
    assert first['localDate']==state()['date']
    # Manual values: blank fields cannot be silently assumed zero. Intentional zero is valid.
    click('manualMeal');p.locator('#mealName').fill('Tisana');click('addMeal')
    assert len(state()['meals'])==1
    fill('Tisana',0,0,0,0);click('addMeal')
    p.locator('#mealName').wait_for(state='detached')
    assert state()['meals'][0]['name']=='Tisana' and state()['meals'][0]['kcal']==0 and not state()['meals'][0]['estimated']
    # Offline exact reference calculation has no provider calls.
    before=len(requests)
    click('describe');p.locator('#description').fill('100 g di riso bianco cotto');click('parseMeal')
    p.locator('#mealkcal').wait_for()
    assert p.locator('#mealkcal').input_value()=='130' and len(requests)==before
    click('close')
    # Non-food response: no retry, no invalid draft.
    photo();mode[0]='nonfood';before=len(requests);click('retryPhotoAI')
    p.get_by_text('Non riesco a riconoscere',exact=False).wait_for()
    assert len(requests)==before+1 and not p.locator('#mealName').input_value();click('close')
    # Correction failure does not erase manual values.
    click('manualMeal');fill('Test correzione',100,2,20,1);p.locator('#mealCorrection').fill('Modifica quantità')
    mode[0]='401';click('correctMeal');p.get_by_text('Accesso AI non autorizzato',exact=False).wait_for()
    assert p.locator('#mealkcal').input_value()=='100';click('close')
    # A withheld response cannot overwrite a manual draft after cancellation.
    photo();mode[0]='late';click('retryPhotoAI');p.wait_for_timeout(150)
    assert len(pending)==1
    click('cancelMealAI');fill('Pasto locale',150,5,20,5)
    pending[0].fulfill(json=response());p.wait_for_timeout(300)
    assert p.locator('#mealName').input_value()=='Pasto locale'
    click('close')
    # New-day drafts require reopening rather than silently saving under another date.
    click('manualMeal');fill('Data obsoleta',100,2,20,1)
    p.clock.set_fixed_time(datetime.now(timezone.utc)+timedelta(days=1));click('addMeal')
    p.locator('#mealName').wait_for(state='detached')
    assert all(x['name']!='Data obsoleta' for x in state()['meals'])
    p.evaluate('k=>{let v=JSON.parse(localStorage.getItem(k));v.profile.age=15;localStorage.setItem(k,JSON.stringify(v));}',key)
    p.reload();p.click('#bottom [data-id=cibo]');p.locator('[data-a=foodTab][data-id=settimana]').click()
    assert p.get_by_text('Nessun obiettivo calorico',exact=False).is_visible()
    assert not p.get_by_text('Target',exact=False).count()
    assert errors==[],errors
    browser.close()
    print('NUTRITION_UI_OK consent, manual zero/blank, local reference, non-food, correction failure, late response, stale date, minor week')
