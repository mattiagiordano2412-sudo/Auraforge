from pathlib import Path
import os
from playwright.sync_api import sync_playwright

url = (Path(__file__).resolve().parents[1] / "App/Web/index.html").as_uri()
storage = 'fitness_rpg_pwa_v2_fixed'
fixture = dict(schema=1, meals=[], targets={'kcal':2100}, onboardingCompleted=True,
               profile=dict(name='Persona',age=24,experience='intermedio',place='palestra'),
               settings=dict(apiKey='gsk_fixture',memoryConsent=True),
               gymPlan=dict(place='palestra',minutes=45,days=[1],daysMap={'1':dict(
                   name='Forza',id='gym-1',muscles='Petto',ex=[dict(
                       name='Panca piana',sets=2,reps=10,rest=90,weight=20,muscles=['Petto'])])}))

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"),args=['--no-sandbox'])
    p = browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3200)
    errors,requests = [],[]
    p.on('pageerror',lambda err:errors.append(str(err)))
    provider={'finish_reason':'stop','message':{'content':'Ho salvato una nuova sessione.'}}
    def respond(route):
        requests.append(route.request.post_data_json)
        route.fulfill(json={'choices':[provider]})
    p.route('https://api.groq.com/**', respond)
    p.goto(url)
    p.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[storage,fixture])
    def state():
        return p.evaluate('k=>JSON.parse(localStorage.getItem(k))',storage)
    def enter():
        p.reload()
        p.locator('#bottom [data-id="trainer"]').click()
    def send(q):
        p.fill('#chatInput',q)
        p.press('#chatInput','Enter')
    def sets():
        return next(x['sets'] for x in state()['gymPlan']['daysMap']['1']['ex'] if x['name']=='Panca piana')
    enter()
    send('Ricorda che preferisco i manubri')
    assert state()['trainerMemories'][-1]['text']=='preferisco i manubri'
    enter()
    assert state()['trainerMemories'][-1]['text']=='preferisco i manubri'
    send('Se ho corso 20 minuti cosa faccio?')
    p.wait_for_selector('#chatInput:enabled')
    assert not state()['workoutArchive']
    assert 'senza un’azione' in state()['trainerChat'][-1]['text']
    send('Non modificare la scheda, usa i manubri')
    p.wait_for_selector('#chatInput:enabled')
    assert 'preferisco i manubri' in requests[-1]['messages'][0]['content']
    assert sets()==2
    count=len(requests)
    send('Modifica panca piana lunedì a 3 serie')
    p.locator('dialog button').first.click()
    p.wait_for_selector('#chatInput:enabled')
    assert sets()==2
    send('Modifica panca piana lunedì a 3 serie')
    p.locator('dialog button').last.click()
    p.wait_for_selector('#chatInput:enabled')
    assert sets()==3 and len(requests)==count
    enter()
    assert sets()==3
    p.click('[data-a="coachHistory"]')
    p.click('[data-a="coachActionLog"]')
    p.click('[data-a="coachUndo"]')
    enter()
    assert sets()==2
    provider.update(finish_reason='length',message={'content':'{"actions":[{"type":"plan_patch","ops":[{"day":1,"op":"rest"}]}]}'})
    send('Modifica la scheda di lunedì')
    p.wait_for_selector('#chatInput:enabled')
    assert sets()==2 and 'non eseguita' in state()['trainerChat'][-1]['text']
    provider.update(finish_reason='stop',message={'content':'{"actions":[{"type":"log_meal"}]}'})
    send('Modifica la scheda di lunedì')
    p.wait_for_selector('#chatInput:enabled')
    assert sets()==2 and not state()['meals']
    send('Ho mangiato 100 g di riso bianco cotto')
    p.locator('dialog').wait_for()
    assert '100 g' in p.locator('dialog').inner_text()
    p.locator('dialog button').first.click()
    p.wait_for_selector('#chatInput:enabled')
    assert not state()['meals']
    send('Ho mangiato 100 g di riso bianco cotto')
    p.locator('dialog button').last.click()
    p.wait_for_selector('#chatInput:enabled')
    assert len(state()['meals'])==1 and state()['meals'][0]['kcal']==130
    p.context.set_offline(True)
    send('Ho corso 20 minuti e camminato 10 minuti')
    p.wait_for_selector('#chatInput:enabled')
    assert not state()['workoutArchive']
    send('Ho corso 20 minuti')
    p.wait_for_selector('#chatInput:enabled')
    assert state()['workoutArchive'][0]['minutes']==20
    enter()
    assert len(state()['workoutArchive'])==1
    send('Ho corso 20 minuti')
    p.wait_for_selector('#chatInput:enabled')
    assert len(state()['workoutArchive'])==1
    p.evaluate('()=>{Storage.prototype.setItem=()=>{throw new DOMException("Quota","QuotaExceededError")}}')
    send('Ricorda che preferisco il bilanciere')
    p.reload()
    assert len(state()['trainerMemories'])==1
    child=state()
    child['profile']['age']=15
    child['settings']['memoryConsent']=False
    child['trainerChat']=[]
    p.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[storage,child])
    p.context.set_offline(False)
    enter()
    count=len(requests)
    send('Aumenta il massimale di panca')
    assert len(requests)==count and sets()==2
    send('Ricorda che preferisco le macchine')
    assert len(state()['trainerMemories'])==1
    provider.update(finish_reason='stop',message={'content':'Prova un deficit di 500 kcal.'})
    send('Come organizzo gli esercizi con i manubri?')
    p.wait_for_selector('#chatInput:enabled')
    assert len(requests)>count and 'preferisco i manubri' not in requests[-1]['messages'][0]['content']
    assert '500 kcal' not in state()['trainerChat'][-1]['text']
    assert errors==[],errors
    browser.close()
    print('COACH_WEB_OK memory/reload, hypothetical, retrieval, preview/cancel/save/undo, partial, unsolicited action, offline, duplicate, quota, minor, opt-out')
