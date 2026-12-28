"""Synthetic mobile keyboard visual-viewport shrink + real sheet focus test.
Chromium does not show the iOS keyboard. Override only viewport height and dispatch
its actual resize event to exercise the same web layout path; native device test remains separate.
"""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=browser.new_page(viewport={'width':320,'height':568},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.set_default_timeout(3000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda r:r.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.evaluate('k=>localStorage.setItem(k,JSON.stringify({schema:1,onboardingCompleted:true,name:"QA",profile:{name:"QA",age:25},targets:{kcal:2100},meals:[]}))',KEY);p.reload()
    def ctrl(a):return p.locator('[data-a='+a+']').first
    def click(a):ctrl(a).click()
    click('settings');assert p.locator('#sheetTitle').evaluate('e=>document.activeElement===e')
    ctrl('ios217Open').focus();p.keyboard.press('Enter');assert p.locator('#sheetTitle').evaluate('e=>document.activeElement===e')
    click('close');assert ctrl('settings').evaluate('e=>document.activeElement===e')
    p.click('#bottom [data-id=cibo]');click('manualMeal');p.locator('#mealName').focus()
    p.evaluate("""()=>{Object.defineProperty(visualViewport,'height',{configurable:true,value:300});visualViewport.dispatchEvent(new Event('resize'));}""")
    p.wait_for_function("document.documentElement.classList.contains('af-keyboard-raised')")
    assert p.locator('#app').bounding_box()['height']==300
    assert p.locator('#app').bounding_box()['y']==0
    assert ctrl('addMeal').bounding_box()['y']+ctrl('addMeal').bounding_box()['height']<=300
    p.locator('#mealName').fill('Pasto QA');p.locator('#mealCorrection').focus();p.wait_for_timeout(80)
    rect=p.locator('#mealCorrection').bounding_box();assert rect['y']>=0 and rect['y']+rect['height']<=300,rect
    assert p.locator('#mealName').input_value()=='Pasto QA'
    p.evaluate("()=>{delete visualViewport.height;visualViewport.dispatchEvent(new Event('resize'));}")
    p.wait_for_function("!document.documentElement.classList.contains('af-keyboard-raised')")
    assert p.locator('#app').bounding_box()['height']==568
    # Pinch zoom does not activate the keyboard-specific layout.
    cdp=p.context.new_cdp_session(p);cdp.send('Emulation.setPageScaleFactor',{'pageScaleFactor':1.5});p.wait_for_timeout(100)
    assert not p.evaluate("document.documentElement.classList.contains('af-keyboard-raised')")
    assert not errors,errors
    print('KEYBOARD_VIEWPORT_UI_OK focused nested sheet, visual-viewport-only shrink, reachable focused form, visible footer, restore and not pinch zoom')
