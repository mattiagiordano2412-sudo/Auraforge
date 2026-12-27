"""Run with Playwright for Python and Chromium (optional CHROMIUM executable path). Only synthetic provider replies."""
import json
from pathlib import Path
from os import getenv
from playwright.sync_api import sync_playwright

source = "La clorofilla assorbe la luce. Le foglie contengono clorofilla. La fotosintesi libera ossigeno."
nodes = [
    dict(id="c", parent="b", label="Luce", relation="assorbe", quote=source[:29]),
    dict(id="a", parent="root", label="Ossigeno", relation="libera", quote=source[-24:]),
    dict(id="b", parent="root", label="Clorofilla", relation="richiede", quote=source[:29]),
    dict(id="d", parent="d", label="Ciclo", relation="ripete", quote=source[:29]),
]
cards = [
    dict(q="Cosa assorbe la clorofilla?", a="Luce", quote=source[:29]),
    dict(q="Cosa assorbe la clorofilla!", a="La luce", quote=source[:29]),
    dict(q="Cosa si libera?", a="Ossigeno", quote=source[-24:]),
    dict(q="Dove si trova la clorofilla?", a="Nelle foglie", quote=source[31:58]),
]
results = [
    dict(title="Fotosintesi", mapType="hierarchy", map=[dict(n,quote="Inventata") for n in nodes]),
    dict(title="Fotosintesi", mapType="hierarchy", map=nodes),
    dict(cards=cards),
    dict(cards=cards[:1]),
    dict(cards=cards),
    dict(score=14, comment="Errato", evidence="radiazione", referenceValid=True),
    dict(score=10, comment="Formulazione equivalente", evidence="radiazione", referenceValid=True),
    dict(cards=cards),
]
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    page = browser.new_page(viewport=dict(width=393,height=852), reduced_motion="reduce")
    page.set_default_timeout(3000)
    errors, requests = [], []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.add_init_script("""window.__forgeState=JSON.stringify({schema:1,meals:[],targets:{},
        onboardingCompleted:true,settings:{apiKey:"gsk_"+"fixture".repeat(7)}})""")
    def reply(route):
        if route.request.url.startswith("file:"):
            return route.continue_()
        if "api.groq.com/" not in route.request.url:
            return route.abort()
        requests.append(route.request.post_data_json["messages"][-1]["content"])
        route.fulfill(json={"choices":[{"finish_reason":"stop","message":{"content":json.dumps(results.pop(0))}}]})
    page.route("**/*", reply)
    page.goto((Path(__file__).resolve().parents[1]/"App/Web/index.html").as_uri())
    def click(action, key=None):
        selector = f'[data-a="{action}"]' + (f'[data-id="{key}"]' if key else '')
        page.locator(selector).first.click()
    try:
        click("tab","studio")
        click("lifeSchoolLearn")
        page.fill("#schoolNotes",source)
        page.select_option("#schoolLevel",label="Primaria")
        click("lifeBf12Format","Mappa")
        click("lifeBf12Run")
        page.wait_for_selector('[data-bf-node="c"]')
        assert page.locator("[data-bf-node]").count()==3
        assert len(requests)==2 and "Primaria" in requests[0]
        page.locator('[data-bf-node="b"]').press("Enter")
        assert page.locator('[data-bf-node="c"].af-node-related').count()==1
        click("lifeBf12Format","Flashcard")
        click("lifeBf12Run")
        page.wait_for_selector(".school-flash")
        assert "1/3" in page.inner_text(".school-flash")
        click("lifeSchoolReveal")
        assert "Passaggio degli appunti" in page.inner_text(".school-flash")
        click("close")
        click("fxOpen","Quiz")
        page.fill("#schoolNotes",source)
        click("fxQuizStart")
        page.get_by_text("Servono almeno tre",exact=False).wait_for()
        click("fxQuizStart")
        page.fill("#fxQuizAnswer","La radiazione luminosa")
        click("fxQuizCheck")
        page.get_by_text("Nessun punteggio",exact=False).wait_for()
        click("fxQuizCheck")
        page.get_by_text("Formulazione equivalente").wait_for()
        click("fxQuizNext")
        assert "2 / 3" in page.inner_text("#overlay")
        click("close")
        assert not page.locator('[data-a="fxOpen"][data-id="Saved"]').count()
        click("lifeSchoolLearn")
        page.fill("#schoolPrompt","Fotosintesi")
        click("lifeBf12Format","Flashcard")
        click("lifeBf12Run")
        page.wait_for_selector(".school-flash")
        click("lifeSchoolReveal")
        click("lifeSchoolCardNext","again")
        click("close")
        page.context.set_offline(True)
        click("fxOpen","Saved")
        click("fxSavedOpen","0")
        assert "1/3" in page.inner_text(".school-flash")
        click("close")
        click("fxReviewStart")
        click("fxReviewReveal")
        assert "Luce" in page.inner_text("#overlay")
        click("fxReviewMark","known")
        assert "Ripasso completato" in page.inner_text("#overlay")
        assert not errors and not results
        print("BRAIN_FORGE_UI_OK",len(requests),"synthetic replies")
    except Exception:
        print(errors, page.inner_text("#overlay")[:600],len(requests))
        raise
    finally:
        browser.close()
