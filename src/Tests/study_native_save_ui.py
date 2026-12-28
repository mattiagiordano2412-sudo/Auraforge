"""Simulates delayed native archive acknowledgements using the actual JS bridge entry point."""
from pathlib import Path
from tempfile import NamedTemporaryFile
from os import getenv
from playwright.sync_api import sync_playwright

with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    page=browser.new_page(viewport={"width":393,"height":852},reduced_motion="reduce")
    page.set_default_timeout(4000)
    errors=[]
    page.on("pageerror",lambda e: errors.append(str(e)))
    page.add_init_script("""(() => {
      const fixture={schema:1,meals:[],targets:{},onboardingCompleted:true};
      const card={subject:'Matematica',topic:'Algebra',q:'Quanto vale 2+2?',a:'4',streak:3,due:'1900-01-01'};
      fixture.fx={cards:{'["matematica","algebra","quanto vale 2+2?"]':card}};
      window.__forgeState=JSON.stringify(fixture);
      window.holdSave=false;window.pendingSaves=[];window.savedJson=null;
      window.webkit={messageHandlers:{forge:{postMessage(request){
        if(request.type==='save'){
          if(window.holdSave)return new Promise((resolve,reject)=>pendingSaves.push({request,resolve,reject}));
          window.savedJson=request.json;return Promise.resolve(true);
        }
        if(request.type==='notificationStatus')return Promise.resolve({granted:false});
        if(request.type==='axiosCredentialsStatus')return Promise.resolve({saved:false});
        return Promise.resolve(true);
      }}}};
      window.resolveSave=ok=>{const save=pendingSaves.shift();if(ok===true)savedJson=save.request.json;save.resolve(ok);};
    })();""")
    page.route("https://**/*",lambda route:route.abort())
    path=Path(__file__).resolve().parents[1]/"App/Web/index.html"
    raw=path.read_text()
    html=raw.replace("\n})();\n</script>\n</body>","\nObject.assign(window,{fxAdvanceDueCard,fxAdvanceSchoolCard,fxState,fxCardKey,fxDate,studyNativeUI:()=>({modal:ui.modal,review:ui.fxReview}),studyReviewBusy:()=>fxReviewPending,openFixtureCards:()=>{const cards=[{q:'Prima carta?',a:'Prima'},{q:'Seconda carta?',a:'Seconda'}];ui.schoolTool={mode:'review',format:'Flashcard',subject:'Storia',topic:'Test',photos:[],result:{output:'Flashcard',title:'Test',cards},cards,index:0,reveal:true,again:[]};ui.modal='lifeSchoolTool';render();},openFixtureQuiz:()=>{ui.fxQuiz={subject:'Storia',topic:'Test',cards:[{q:'Quando?',a:'Ieri'}],index:0,scores:[]};ui.modal='fxQuiz';callGroqAPI=async()=>({ok:true,text:JSON.stringify({score:9,comment:'Corretta',evidence:'Ieri',referenceValid:true})});render();}});\n})();\n</script>\n</body>")
    assert html!=raw
    with NamedTemporaryFile(suffix=".html",dir=path.parent,mode="w",delete=True) as testpage:
        testpage.write(html);testpage.flush()
        page.goto(Path(testpage.name).as_uri())
    page.wait_for_timeout(1200)
    key='["matematica","algebra","quanto vale 2+2?"]'
    def click(action,key=None):
        selector=f'[data-a="{action}"]'+(f'[data-id="{key}"]' if key else '')
        page.locator(selector).first.click()
    def streak():
        return page.evaluate("k=>fxState().cards[k].streak",key)
    def pending():
        return page.evaluate("pendingSaves.length")
    click("tab","studio"); click("fxReviewStart"); click("fxReviewReveal")
    page.evaluate("holdSave=true")
    click("fxReviewMark","known")
    page.wait_for_function("pendingSaves.length===1")
    assert page.locator('[data-a="fxReviewMark"][data-id="known"]').is_disabled()
    assert "1 / 1" in page.inner_text("#overlay")
    # Call the same action directly too, bypassing native disabled click suppression.
    page.evaluate("fxAdvanceDueCard('known')")
    assert pending()==1
    page.evaluate("resolveSave(false)")
    page.wait_for_function("!studyReviewBusy()")
    assert streak()==3 and page.locator('[data-a="fxReviewMark"][data-id="known"]').is_enabled()
    assert "Ripasso completato" not in page.inner_text("#overlay")
    # Retry; a successful ACK is the only one that completes the card.
    click("fxReviewMark","again")
    page.wait_for_function("pendingSaves.length===1")
    page.evaluate("resolveSave(true)")
    page.get_by_text("Ripasso completato").wait_for()
    assert streak()==0
    assert page.evaluate("k=>JSON.parse(savedJson).fx.cards[k].streak",key)==0
    click("close"); click("fxReviewStart"); click("fxReviewReveal")
    click("fxReviewMark","again")
    page.wait_for_function("pendingSaves.length===1")
    click("close")
    page.evaluate("resolveSave(true)")
    page.wait_for_function("!studyReviewBusy()")
    assert page.evaluate("studyNativeUI().modal")!="fxReview"
    # Fresh Brain Forge cards, through their own active UI action.
    page.evaluate("openFixtureCards()")
    click("lifeSchoolCardNext","known")
    page.wait_for_function("pendingSaves.length===1")
    assert page.locator('[data-a="lifeSchoolCardNext"][data-id="known"]').is_disabled()
    page.evaluate("resolveSave(false)")
    page.wait_for_function("!studyReviewBusy()")
    assert "1/2" in page.inner_text(".school-flash")
    click("lifeSchoolCardNext","known")
    page.wait_for_function("pendingSaves.length===1")
    page.evaluate("resolveSave(true)")
    page.get_by_text("Seconda carta?",exact=True).wait_for()
    assert "2/2" in page.inner_text(".school-flash")
    # Oral grading is available when the review-card save fails, but never represented as saved.
    page.evaluate("openFixtureQuiz()")
    page.fill("#fxQuizAnswer","Ieri")
    click("fxQuizCheck")
    page.wait_for_function("pendingSaves.length===1")
    assert not page.locator('[data-a="fxQuizNext"]').count()
    page.evaluate("resolveSave(false)")
    page.get_by_text("la scheda di ripasso non è stata salvata",exact=False).wait_for()
    assert "9/10" in page.inner_text("#overlay")
    assert not errors,errors
    print("BRAIN_FORGE_NATIVE_SAVE_OK delayed ACK blocks advance, duplicate tap ignored, false ACK rollback, retry once, stale route untouched, fresh cards and quiz")
    browser.close()
