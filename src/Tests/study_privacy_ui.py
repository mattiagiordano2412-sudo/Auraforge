"""Regression for source grounding, optional school data transmission, card preservation, and homework validation."""
from pathlib import Path
from os import getenv
import json
from tempfile import NamedTemporaryFile
from playwright.sync_api import sync_playwright

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    page = browser.new_page(viewport={"width":393,"height":852},reduced_motion="reduce")
    page.set_default_timeout(4000)
    page.add_init_script("""window.__forgeState=JSON.stringify({schema:1,meals:[],targets:{},
      onboardingCompleted:true,settings:{apiKey:"gsk_"+"fixture".repeat(7)}})""")
    requests, errors = [], []
    def reply(route):
        if route.request.url.startswith("file:"):
            return route.continue_()
        if "api.groq.com/" not in route.request.url:
            return route.abort()
        req = route.request.post_data_json["messages"][-1]["content"]
        requests.append(req)
        if "Consegna identica" in req:
            result = {"items":[]}
        else:
            result = {
              "title": "Fotosintesi", "explanation": "TESTO NON CITATO",
              "sections":[{"heading":"Clorofilla","text":"Assorbe luce","quote":"La clorofilla assorbe la luce."}]}
        route.fulfill(json={"choices":[{"finish_reason":"stop","message":{"content":json.dumps(result)}}]})
    page.route("**/*", reply)
    page.on("pageerror", lambda exc:errors.append(str(exc)))
    path=Path(__file__).resolve().parents[1]/"App/Web/index.html"
    html=path.read_text().replace("\n})();\n</script>\n</body>", "\nObject.assign(window,{life,studyDayPlus,axiosState,store,fxState,fxReviewStore,fxDate,coachNorm,fxCardKey,hwValidate,mergeSchoolTasks});\n})();\n</script>\n</body>")
    assert html!=path.read_text()
    with NamedTemporaryFile(suffix=".html",dir=path.parent,mode="w",delete=True) as testpage:
        testpage.write(html)
        testpage.flush()
        page.goto(Path(testpage.name).as_uri())
    page.evaluate("""() => {
      life().exams.push({id:'private',subject:'Scienze',title:'Consegna identica '.repeat(15),date:studyDayPlus(1),
        done:false,source:'axios'});
      axiosState().shareCoach=false; store();
    }""")
    def click(action, key=None):
        selector = f'[data-a="{action}"]' + (f'[data-id="{key}"]' if key else '')
        page.locator(selector).first.click()
    click("tab","studio")
    page.wait_for_timeout(1600)
    assert not requests, "Opening Studio silently sent private assignments to Groq"
    page.once("dialog", lambda d: d.dismiss())
    click("lifeBfSummarize")
    page.wait_for_timeout(200)
    assert not requests, "Declined consent still transmitted assignment"
    click("lifeSchoolLearn")
    page.fill("#schoolNotes", "La clorofilla assorbe la luce.")
    click("lifeBf12Run")
    page.get_by_text("Passaggio degli appunti",exact=True).wait_for()
    assert "TESTO NON CITATO" not in page.inner_text("#overlay")
    assert len(requests)==1
    page.evaluate("""async () => {
      const f=fxState();f.cards={};const topic={subject:'Matematica',topic:'Algebra'};
      for(let i=0;i<357;i++){await fxReviewStore(topic,{q:'Domanda '+i,a:'risposta '+i},true)}
      await fxReviewStore(topic,{q:'Quanto vale -2?',a:'-2'},true);
      await fxReviewStore(topic,{q:'Quanto vale +2?',a:'+2'},false);
      if(Object.keys(f.cards).length!==359)throw Error('Historical cards lost or mathematical signs conflated');
      const common={subject:'Matematica',date:studyDayPlus(1),source:'axios'};
      const before=life().exams;
      life().exams=[{...common,id:'a',title:'Calcola -2',done:false},
        {...common,id:'b',title:'Calcola +2',done:true,completedAt:'2026-12-27'},
        {...common,id:'c',title:'Calcola -2',done:true,completedAt:'2026-12-26'}];
      mergeSchoolTasks();
      if(life().exams.length!==2||life().exams[0].completedAt!=='2026-12-26')throw Error('Different assignments or completion dates lost');
      life().exams=before;
      const legacyCard={...topic,q:'Carta precedente',a:'risposta',streak:3,due:fxDate()};
      f.cards[coachNorm(topic.subject+' '+topic.topic+' '+legacyCard.q).slice(0,350)]=legacyCard;
      await fxReviewStore(topic,legacyCard,true);
      if(f.cards[fxCardKey(topic,legacyCard)].streak!==4||Object.keys(f.cards).length!==360)throw Error('Legacy review history lost during key migration');
      const item={id:'e1',question:'Calcola 2+2'};
      for(const row of [null,{id:'e1',status:'solved',answer:'4'}]){
        let rejected=false;try{hwValidate({answers:[row,{id:'e1',status:'solved',answer:'4'},{id:'e1',status:'solved',answer:'5'}]},[item],'solve')}catch(e){rejected=true}
        if(!rejected)throw Error('Accepted duplicate homework answer');
      }
    }""")
    assert not errors, errors
    print("BRAIN_FORGE_PRIVACY_OK: explicit consent, uncited prose, 360 retained cards, signed math keys, legacy migration, distinct assignments/completion date preserved, duplicate homework rejected")
    browser.close()
