"""Full history graph, recorded vs profile value, age-appropriate neutral weight display."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
url=(Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri()
fixture={'schema':1,'meals':[],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24,'weightKg':88},'weight':88,'weightGoal':70,'weights':[{'date':'2024-01-03','weight':79},{'date':'2023-01-01','weight':81},{'date':'2025-02-31','weight':100}]}
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
 p=b.new_page(viewport={'width':320,'height':568},is_mobile=True,reduced_motion='reduce')
 errors=[];p.on('pageerror',lambda e:errors.append(str(e)));p.route('https://**/*',lambda r:r.abort());p.goto(url)
 def state(v):p.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[KEY,v]);p.reload()
 def show():p.click('[data-id=progressi]');return p.locator('#screen').inner_text()
 state(fixture);adult=show();assert 'Ultima pesata registrata' in adult and '79,0' in adult and '2 pesate' in adult and 'Variazione registrata' in adult and 'Obiettivo personale' in adult
 assert p.get_attribute('svg.chart','aria-label')=='2 pesate registrate dal 2023-01-01 al 2024-01-03'
 fixture['profile']['age']=16;state(fixture);minor=show();assert 'Ultima pesata registrata' in minor and 'Obiettivo personale' not in minor and 'Variazione registrata' not in minor and 'professionista' in minor
 fixture['weights']=[];state(fixture);empty=show();assert 'Peso nel profilo' in empty and 'Nessuna pesata con data valida' in empty
 assert not errors,errors
 print('WEIGHT_PROGRESS_UI_OK all-time chronological, recorded vs profile, neutral age-appropriate display, malformed date')
