"""Settings save remains reachable while a long form or keyboard is active."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    for w,h,keyboard,offset in [(320,568,300,0),(402,778,409,180),(430,932,540,95)]:
        p=browser.new_page(viewport={'width':w,'height':h},is_mobile=True,reduced_motion='reduce')
        p.route('https://**/*',lambda r:r.abort());p.set_default_timeout(3000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
        p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
        p.evaluate('k=>localStorage.setItem(k,JSON.stringify({schema:1,onboardingCompleted:true,name:"QA",profile:{name:"QA",age:25},targets:{kcal:2100},meals:[]}))',KEY);p.reload();p.locator('[data-a=settings]').first.click()
        save=p.get_by_role('button',name='Salva impostazioni');assert save.count()==1
        assert save.evaluate('e=>e.closest(".sheet-footer")!==null') and save.bounding_box()['y']+save.bounding_box()['height']<=h
        p.locator('#profileName').fill('QASavedName');p.locator('#profileName').focus()
        p.evaluate("([h,t])=>{Object.defineProperty(visualViewport,'height',{configurable:true,value:h});Object.defineProperty(visualViewport,'offsetTop',{configurable:true,value:t});visualViewport.dispatchEvent(new Event('resize'));}",[keyboard,offset])
        p.wait_for_function("document.documentElement.classList.contains('af-keyboard-raised')")
        assert save.bounding_box()['y']>=offset and save.bounding_box()['y']+save.bounding_box()['height']<=keyboard+offset
        assert save.bounding_box()['height']>=44
        # Validation keeps the open form and does not commit the changed name.
        p.locator('#goalWeight').fill('999');save.click()
        assert p.locator('.sheet').count()==1 and p.evaluate('k=>JSON.parse(localStorage.getItem(k)).name',KEY)=='QA'
        assert p.locator('#profileName').input_value()=='QASavedName'
        p.locator('#goalWeight').fill('70');save.click();p.wait_for_function("!document.querySelector('.sheet')")
        assert p.evaluate('k=>JSON.parse(localStorage.getItem(k)).name',KEY)=='QASavedName'
        assert p.evaluate('k=>JSON.parse(localStorage.getItem(k)).weightGoal',KEY)==70
        p.evaluate("()=>{delete visualViewport.height;delete visualViewport.offsetTop;visualViewport.dispatchEvent(new Event('resize'));}")
        p.wait_for_function("!document.documentElement.classList.contains('af-keyboard-raised')")
        p.reload();assert p.evaluate('k=>JSON.parse(localStorage.getItem(k)).name',KEY)=='QASavedName'
        assert not errors,errors;p.close();print('SETTINGS_FOOTER_UI_OK',w,h)
