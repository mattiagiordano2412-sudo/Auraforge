"""Reproduce race from selecting a photo to requesting a generated study result."""
from pathlib import Path
from os import getenv
from io import BytesIO
from PIL import Image
from playwright.sync_api import sync_playwright
import json

with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    p=browser.new_page(viewport={"width":393,"height":852},reduced_motion="reduce")
    p.set_default_timeout(4000)
    requests=[]
    p.add_init_script("""window.__forgeState=JSON.stringify({schema:1,meals:[],targets:{},
      onboardingCompleted:true,settings:{apiKey:"gsk_"+"fixture".repeat(7)}});
      const original=FileReader.prototype.readAsDataURL;FileReader.prototype.readAsDataURL=function(f){setTimeout(()=>original.call(this,f),700);};""")
    def reply(route):
        if route.request.url.startswith("file:"):return route.continue_()
        if 'api.groq.com/' not in route.request.url:return route.abort()
        requests.append(route.request.post_data_json)
        content=json.dumps(requests[-1],ensure_ascii=False)
        if "Leggi tutti gli esercizi assegnati" in content:
            result={"title":"Matematica","exercises":[{"id":"1","page":1,"question":"Calcola 2+2","context":""}]}
        elif "Controlla segni, sostituzione" in content:
            result={"answers":[{"id":"e1","status":"solved","answer":"4","steps":"2 + 2 = 4"}]}
        else:result={"title":"Lettura","sections":[{"heading":"Esercizio","text":"Una spiegazione"}]}
        route.fulfill(json={"choices":[{"finish_reason":"stop","message":{"content":json.dumps(result)}}]})
    p.route("**/*",reply)
    p.goto((Path(__file__).resolve().parents[1]/"App/Web/index.html").as_uri())
    p.locator('[data-a="tab"][data-id="studio"]').click()
    p.locator('[data-a="lifeSchoolLearn"]').first.click()
    p.fill("#schoolPrompt","Leggi la pagina")
    img=BytesIO();Image.new("RGB",(24,24),"white").save(img,format="PNG")
    p.locator("#schoolPhotos").set_input_files({"name":"pagina.png","mimeType":"image/png","buffer":img.getvalue()})
    run=p.locator('[data-a="lifeBf12Run"]')
    if run.is_enabled():
        run.evaluate("el=>el.click()")
    p.wait_for_timeout(150)
    assert not requests, "Generated result started before the selected photo was decoded"
    p.wait_for_selector(".school-photo")
    assert run.is_enabled()
    run.click()
    p.get_by_text("Una spiegazione",exact=True).wait_for()
    assert len(requests)==1
    assert "image_url" in json.dumps(requests[0]),"Photo was omitted from request"
    p.locator('[data-a="close"]').first.click()
    p.locator('[data-a="lifeSchoolHelp"]').first.click()
    p.fill("#schoolPrompt","Leggi anche questa pagina")
    p.locator("#schoolPhotos").set_input_files({"name":"compito.png","mimeType":"image/png","buffer":img.getvalue()})
    run=p.locator('[data-a="hw217Run"]')
    assert run.is_disabled()
    p.wait_for_timeout(150)
    assert len(requests)==1
    p.wait_for_selector(".school-photo")
    run.click()
    p.get_by_text("Risposta: 4",exact=False).wait_for()
    assert len(requests)==3 and all("image_url" in json.dumps(r) for r in requests[1:])
    print("BRAIN_FORGE_PHOTO_LOADING_OK study and homework providers wait for photo decoding; original photo retained across two homework requests")
    browser.close()
