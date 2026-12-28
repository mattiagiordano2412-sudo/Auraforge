"""Simulate mobile WebKit visual viewport panning in addition to resizing (not real iOS keyboard)."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':402,'height':778},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(4000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda r:r.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web'/os.getenv('FORGE_INDEX','index.html')).as_uri())
    p.evaluate('k=>localStorage.setItem(k,JSON.stringify({schema:1,onboardingCompleted:true,name:"QA",profile:{name:"QA",age:25},targets:{kcal:2100},meals:[]}))',KEY);p.reload()
    p.locator('[data-a=settings]').first.click();p.locator('#profileName').fill('QA keyboard')
    p.evaluate("""()=>{Object.defineProperty(visualViewport,'height',{configurable:true,value:408});Object.defineProperty(visualViewport,'offsetTop',{configurable:true,value:180});visualViewport.dispatchEvent(new Event('resize'));}""")
    p.wait_for_function("document.documentElement.classList.contains('af-keyboard-raised')")
    def measure():
        return p.evaluate("""()=>Object.fromEntries(['#app','.sheet-top','.sheet-body','#profileName'].map(q=>{const el=document.querySelector(q),r=el.getBoundingClientRect();return [q,{top:r.top,bottom:r.bottom,scrollHeight:el.scrollHeight,clientHeight:el.clientHeight,position:getComputedStyle(el).position}]}))""")
    print(measure())
    rect=measure();assert rect['#app']['top']==180 and rect['#app']['bottom']==588,rect
    assert rect['.sheet-top']['top']>=180 and rect['.sheet-body']['bottom']<=588,rect
    p.evaluate("()=>{Object.defineProperty(visualViewport,'offsetTop',{configurable:true,value:90});visualViewport.dispatchEvent(new Event('scroll'));}")
    p.wait_for_function("document.querySelector('#app').getBoundingClientRect().top===90")
    p.locator('[data-a=saveSettings]').first.scroll_into_view_if_needed()
    rect=p.locator('[data-a=saveSettings]').first.bounding_box()
    assert rect['y']>=90 and rect['y']+rect['height']<=498,rect
    p.evaluate("()=>{delete visualViewport.height;delete visualViewport.offsetTop;visualViewport.dispatchEvent(new Event('resize'));}")
    p.wait_for_function("!document.documentElement.classList.contains('af-keyboard-raised')")
    assert p.locator('#app').bounding_box()['y']==0
    assert p.locator('#profileName').input_value()=='QA keyboard'
    assert not errors,errors
    print('KEYBOARD_OFFSET_UI_OK resize and pan, reachable sheet save, restore')
