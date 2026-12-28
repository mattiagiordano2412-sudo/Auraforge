import os,time,statistics
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[1]/'App/Web/index.html'
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
 p=b.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
 p.route('https://**/*',lambda r:r.abort())
 p.goto(ROOT.as_uri())
 p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'QA',profile:{name:'QA',age:24},workoutArchive:Array.from({length:5000},(_,i)=>({id:i,name:'Test '+i,localDate:'2025-11-10',setsLogged:Array.from({length:8},(_,j)=>({exercise:j%2?'Panca piana':'Squat',muscles:j%2?['Petto','Spalle']:['Quadricipiti','Glutei'],weight:40,reps:10}))}))}))''',KEY)
 p.reload()
 p.click('[data-id=Heat]')
 print('Muscle chart fixture 5,000 workouts x 8 sets; 40,000 recorded sets')
 timings=p.evaluate('''async()=>{const out=[]; for(let i=0;i<12;i++){const btn=document.querySelector('button[data-a=rankedMuscle][data-id='+ (i%2?'Spalle':'Petto') +']');if(!btn)throw Error('missing');const at=performance.now();btn.click();out.push(performance.now()-at);await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));}return out}''')
 print('handler ms', [round(x,2) for x in timings], 'median', round(statistics.median(timings),2))
 b.close()
