"""A multi-year graph distinguishes dates, reports its range and uses the latest reading as the new-entry starting value."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
KEY='fitness_rpg_pwa_v2_fixed'
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    for w,h in [(320,568),(430,932)]:
        p=browser.new_page(viewport={'width':w,'height':h},is_mobile=True,reduced_motion='reduce')
        p.set_default_timeout(3000);errors=[];p.on('pageerror',lambda e: errors.append(str(e)));p.route('https://**/*',lambda r:r.abort())
        p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
        p.evaluate('''k=>localStorage.setItem(k,JSON.stringify({schema:1,onboardingCompleted:true,name:"QA",profile:{name:"QA",age:25,weightKg:68},weight:68,targets:{kcal:2100},meals:[],weights:[{date:'2020-03-04',weight:75},{date:'2022-10-12',weight:87},{date:'2024-08-03',weight:63},{date:'2025-11-09',weight:75}]}))''',KEY);p.reload();p.click('[data-id=progressi]')
        screen=p.locator('#screen');assert '4 mar 2020' in screen.inner_text() and '9 nov 2025' in screen.inner_text()
        assert 'Intervallo registrato: 63,0–87,0 kg' in screen.inner_text()
        chart=p.locator('svg.chart');assert chart.get_attribute('aria-describedby')=='weight-chart-description';assert '63,0–87,0 kg' in p.locator('#weight-chart-description').text_content()
        assert screen.evaluate('e=>e.scrollWidth<=e.clientWidth+1')
        if os.getenv('SNAPS'):p.screenshot(path=os.path.join(os.environ['SNAPS'],f'{w}-progress.png'))
        btn=p.locator('[data-a=weigh]').first;btn.click();assert p.locator('#newWeight').input_value()=='75'
        # Opening the form alone does not alter the historic measurement values.
        assert p.evaluate('k=>JSON.parse(localStorage.getItem(k)).weights.length',KEY)==4
        p.keyboard.press('Escape');assert btn.evaluate('e=>document.activeElement===e')
        # Zoom and zoom restore do not leave the progress navigation or controls inaccessible.
        cdp=p.context.new_cdp_session(p);cdp.send('Emulation.setPageScaleFactor',{'pageScaleFactor':1.5});assert p.evaluate('visualViewport.scale')==1.5
        cdp.send('Emulation.setPageScaleFactor',{'pageScaleFactor':1});btn.click();p.locator('#newWeight').fill('74.5');p.locator('[data-a=saveWeight]').first.click()
        p.wait_for_function('k=>JSON.parse(localStorage.getItem(k)).weights.length===5',arg=KEY);assert p.locator('#screen').get_by_text('74,5',exact=False).count()>0
        assert not errors,errors;p.close();print('PROGRESS_CHART_USABILITY_OK',w,h)
