"""Verify local feedback does not obscure the save button or resize the viewport."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    for width,height in [(320,568),(430,932)]:
        p=browser.new_page(viewport={'width':width,'height':height},is_mobile=True,reduced_motion='reduce')
        p.set_default_timeout(3000);p.route('https://**/*',lambda r:r.abort());p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
        p.evaluate('k=>localStorage.setItem(k,JSON.stringify({schema:1,onboardingCompleted:true,name:"QA",targets:{kcal:2100},profile:{name:"QA",age:25},meals:[]}))',KEY);p.reload();p.click('#bottom [data-id=cibo]')
        before=p.locator('#screen').bounding_box()['height'];p.locator('[data-a=manualMeal]').first.click()
        p.locator('[data-a=addMeal]').first.click();p.locator('#toast .toast').wait_for()
        assert p.locator('#screen').bounding_box()['height']==before
        toast=p.locator('#toast .toast').bounding_box();save=p.locator('[data-a=addMeal]').first.bounding_box()
        assert toast['y']+toast['height']<save['y'],(toast,save)
        assert p.locator('#toast').evaluate('e=>getComputedStyle(e).pointerEvents')=='none'
        # Narrow input and action have independent full-width rows rather than cropped text.
        if width==320:
            a=p.locator('#mealCorrection').bounding_box();b=p.locator('[data-a=correctMeal]').first.bounding_box();assert b['y']>=a['y']+a['height']
        assert p.locator('.sheet-body').evaluate('e=>e.scrollWidth<=e.clientWidth+1')
        p.locator('[data-a=close]').first.click();p.click('#bottom [data-id=allenamento]');p.locator('[data-a=routineLibrary]').first.click();assert 'Nessuna scheda salvata' in p.inner_text('.sheet-body')
        assert p.locator('.sheet-body').evaluate('e=>e.scrollWidth<=e.clientWidth+1')
        p.close();print('PASS nonblocking feedback, unchanged layout and meal form/routine library:',width)
