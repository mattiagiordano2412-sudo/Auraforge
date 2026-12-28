"""Synthetic fixture: small comparison map, grading validation, school calendar, and failed local review save."""
import json
from pathlib import Path
from tempfile import NamedTemporaryFile
from os import getenv
from playwright.sync_api import sync_playwright

cards=[dict(q="Cosa assorbe la clorofilla?",a="Luce"),dict(q="Dove si trova?",a="Foglie"),dict(q="Quale gas è liberato?",a="Ossigeno")]
map_nodes=[
 dict(id="r1",parent="root",label="Cellula animale",relation="tipo di"),
 dict(id="r2",parent="root",label="Cellula vegetale",relation="tipo di"),
 dict(id="a",parent="r1",label="Membrana",relation="possiede",tag="Struttura"),
 dict(id="b",parent="r2",label="Parete cellulare",relation="possiede",tag="Struttura"),
 dict(id="c",parent="b",label="Cellulosa",relation="contiene"),
]
results=[
 dict(title="Cellule",mapType="comparison",map=map_nodes),
 dict(cards=cards),
 dict(score=10,comment="corretto",evidence="a",referenceValid=True),
 dict(score=9,comment="Formulazione equivalente",evidence="radiazione luminosa",referenceValid=True),
]
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    page=browser.new_page(viewport={"width":320,"height":568},reduced_motion="reduce")
    page.set_default_timeout(4000)
    errors=[]
    page.on("pageerror",lambda e: errors.append(str(e)))
    page.add_init_script('window.__forgeState=JSON.stringify({schema:1,meals:[],targets:{},onboardingCompleted:true,settings:{apiKey:"gsk_"+"fixture".repeat(7)}})')
    def reply(route):
        if route.request.url.startswith("file:"):return route.continue_()
        if "api.groq.com/" not in route.request.url:return route.abort()
        route.fulfill(json={"choices":[{"finish_reason":"stop","message":{"content":json.dumps(results.pop(0))}}]})
    page.route("**/*",reply)
    path=Path(__file__).resolve().parents[1]/"App/Web/index.html"
    raw=path.read_text()
    html=raw.replace("\n})();\n</script>\n</body>","\nObject.assign(window,{life,studyDayPlus,schoolReminderPrefs,schoolUpcoming,smartReminderSchedule,fxState,fxReviewStore,fxCardKey,fxDate,lifeDay,axiosState});\nschoolCutoff=()=>true;\n})();\n</script>\n</body>")
    assert html!=raw
    with NamedTemporaryFile(suffix=".html",dir=path.parent,mode="w",delete=True) as testpage:
        testpage.write(html);testpage.flush()
        page.goto(Path(testpage.name).as_uri())
    def click(action,key=None):
        selector=f'[data-a="{action}"]'+(f'[data-id="{key}"]' if key else '')
        page.locator(selector).first.click()
    click("tab","studio")
    click("lifeSchoolLearn")
    page.fill("#schoolPrompt","Cellule")
    click("lifeBf12Format","Mappa")
    click("lifeBf12Run")
    page.wait_for_selector('[data-bf-node="c"]')
    graph=page.locator(".bf-map")
    assert graph.locator('[role="button"] [role="button"]').count()==0
    assert graph.evaluate("(g)=>g.scrollWidth<=g.clientWidth"),"Comparison map overflows 320pt viewport"
    graph.locator('[data-bf-node="b"]').press("Enter")
    assert graph.locator('[data-bf-node="c"].af-node-related').count()==1
    click("close")
    click("fxOpen","Quiz")
    page.fill("#fxQuizTopic","Fotosintesi")
    click("fxQuizStart")
    page.fill("#fxQuizAnswer","Assorbe la radiazione luminosa")
    click("fxQuizCheck")
    page.get_by_text("Nessun punteggio",exact=False).wait_for()
    click("fxQuizCheck")
    page.get_by_text("Formulazione equivalente",exact=False).wait_for()
    assert "9/10" in page.inner_text("#overlay")
    click("close")
    page.evaluate("""async () => {
      const l=life(),day=lifeDay(),next=studyDayPlus(1);
      l.exams=[{id:'home1',subject:'Scienze',title:'Compito breve',date:day,done:false},
        {id:'test1',subject:'Storia',title:'Verifica',date:next,done:false}];
      if(!schoolUpcoming().some(x=>x.id==='home1'))throw Error('Pending today hidden after cutoff');
      axiosState().reminders=true;l.schoolReminderPrefs={homework:false};
      const migrated=schoolReminderPrefs();
      if(migrated.homework!==false||migrated.tests!==true||migrated.time!=='17:00')throw Error('Partial preferences not migrated');
      // Midnight local date permits day-before test alert.
      const now=new Date(day+'T00:00:00');
      let items=smartReminderSchedule(now);
      if(items.some(x=>x.id==='school-home1')||!items.some(x=>x.id==='school-test1'))throw Error('School reminder toggles ignored');
      l.exams[1].done=true;
      items=smartReminderSchedule(now);
      if(items.some(x=>x.id==='school-test1'))throw Error('Completed exam still scheduled');
      const d={subject:'Matematica',topic:'Algebra'},c={q:'Quanto vale 2+2?',a:'4'};
      const saved=await fxReviewStore(d,c,true),key=fxCardKey(d,c),old=fxState().cards[key].streak,reviewedDay=fxState().reviewedDay;
      if(!saved)throw Error('Baseline card save failed');
      const setItem=Storage.prototype.setItem;
      Storage.prototype.setItem=()=>{throw new DOMException('test quota','QuotaExceededError')};
      try{
        if(await fxReviewStore(d,c,true)!==false||fxState().cards[key].streak!==old||fxState().reviewedDay!==reviewedDay)
          throw Error('Failed save advanced card schedule');
      }finally{Storage.prototype.setItem=setItem}
    }""")
    assert not errors and not results, (errors,results)
    print("BRAIN_FORGE_SCHEDULE_OK: 320px map, no nested controls, invalid evidence rejected, equivalent answer, today's tasks, reminder preference migration/completion, quota rollback")
    browser.close()
