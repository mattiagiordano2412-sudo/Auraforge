"""Replaced archive must invalidate memoized muscle and records summaries without reload."""
import json,os,datetime
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'; today=datetime.date.today().isoformat()
def fixture(n):
 return {'schema':1,'meals':[],'targets':{'kcal':2100},'onboardingCompleted':True,'name':'QA','profile':{'name':'QA','age':24},'date':today,'workoutArchive':[{'id':i,'localDate':today,'setsLogged':[{'exercise':'Panca piana','muscles':['Petto'],'weight':40+i,'reps':8}]} for i in range(n)]}
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
 p=b.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
 p.route('https://**/*',lambda r:r.abort());p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
 p.evaluate('([k,v])=>localStorage.setItem(k,JSON.stringify(v))',[KEY,fixture(1)]);p.reload()
 def check(n):
  p.click('[data-id=Heat]');p.locator('button[data-a=rankedMuscle][data-id=Petto]').click();assert str(n)+' serie' in p.inner_text('.ranked-stage');p.click('[data-a=close]')
  p.click('[data-a=settings]');p.click('[data-a=fxOpen][data-id=Records]');assert str(39+n)+',0 kg' in p.inner_text('.sheet-body');p.click('[data-a=close]')
 check(1);p.click('[data-a=settings]');p.once('dialog',lambda d:d.accept())
 p.locator('#importJson').set_input_files({'name':'test.json','mimeType':'application/json','buffer':json.dumps({'state':fixture(3)}).encode()})
 p.wait_for_function('k=>JSON.parse(localStorage.getItem(k)).workoutArchive.length===3',arg=KEY)
 check(3);print('HISTORY_CACHE_UI_OK archive replacement invalidates muscle and record summaries without reload')
