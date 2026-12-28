"""Verify revoking Axios sharing quarantines prior school-derived chat without deleting local history."""
from pathlib import Path
from os import getenv
from datetime import date,timedelta
import json
from playwright.sync_api import sync_playwright
KEY="fitness_rpg_pwa_v2_fixed"
secret="ZEFIRO-PRIVATE-977"
oldsecret="Legacy-Xylophone-777"
fixture={"schema":1,"meals":[],"targets":{},"onboardingCompleted":True,
 "settings":{"apiKey":"gsk_"+"fixture"*7},"profile":{"age":19},
 "trainerChat":[{"role":"trainer","text":oldsecret}],
 "life":{"axios":{"shareCoach":True},"exams":[{"id":"private","subject":"Scienze","title":secret,"date":str(date.today()+timedelta(days=1)),"done":False,"source":"axios"}]}}
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    p=browser.new_page(viewport={"width":393,"height":852},reduced_motion="reduce")
    p.set_default_timeout(4000)
    requests,errors=[],[]
    p.on("pageerror",lambda e:errors.append(str(e)))
    reply=f"Leggi {secret}."
    def respond(route):
        requests.append(route.request.post_data_json)
        route.fulfill(json={"choices":[{"finish_reason":"stop","message":{"content":reply}}]})
    p.route("https://api.groq.com/**",respond)
    p.goto((Path(__file__).resolve().parents[1]/"App/Web/index.html").as_uri())
    p.evaluate("([k,v])=>localStorage.setItem(k,JSON.stringify(v))",[KEY,fixture])
    p.reload()
    def click(a,i=None):
        p.locator(f'[data-a="{a}"]'+(f'[data-id="{i}"]' if i else "")).first.click()
    def send(q):
        p.fill("#chatInput",q);p.press("#chatInput","Enter")
        p.wait_for_selector("#chatInput:enabled")
    def state():
        return p.evaluate("k=>JSON.parse(localStorage.getItem(k))",KEY)
    click("tab","trainer")
    send("Organizza il mio studio domani")
    assert secret in json.dumps(requests[-1],ensure_ascii=False)
    assert secret in state()["trainerChat"][-1]["text"]
    click("tab","studio");click("lifeAxios");click("lifeAxiosShare")
    assert state()["life"]["axios"]["shareCoach"]==False
    click("close");click("tab","trainer")
    reply="Pausa neutra."
    send("Consigliami una pausa")
    payload=json.dumps(requests[-1],ensure_ascii=False)
    assert secret not in payload and oldsecret not in payload, "Revoked Axios context was resent via prior chat"
    assert any(secret in x["text"] for x in state()["trainerChat"])
    reply="Una buona abitudine."
    send("Come posso rilassarmi meglio?")
    assert "Pausa neutra." in json.dumps(requests[-1],ensure_ascii=False),"New safe conversation context unnecessarily lost"
    p.reload();click("tab","trainer")
    send("Come va oggi?")
    payload=json.dumps(requests[-1],ensure_ascii=False)
    assert secret not in payload and oldsecret not in payload
    assert not errors,errors
    print("SCHOOL_CONSENT_HISTORY_OK revoke prevents private/legacy history resend, safe newer replies retained, survives reload")
    browser.close()
