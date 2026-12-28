"""Exercise deep onboarding and fitness controls at small/large mobile viewport.
Desktop Chromium tests; not a substitute for VoiceOver or live iOS device tests.
"""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    for width,height,scheme in [(320,568,'dark'),(430,932,'light')]:
        p=browser.new_page(viewport={'width':width,'height':height},is_mobile=True,has_touch=True,reduced_motion='reduce',color_scheme=scheme)
        errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
        p.route('https://**/*',lambda r:r.abort());p.set_default_timeout(2500)
        p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
        def ctrl(action,suffix=''):return p.locator('[data-a='+action+']'+suffix).first
        def click(action,suffix=''):ctrl(action,suffix).click()
        def audit(name):
            target=p.locator('.sheet-body') if p.locator('.sheet-body').count() else p.locator('#screen')
            assert target.evaluate('e=>e.scrollWidth<=e.clientWidth+1'),(width,name)
            if os.getenv('SNAPS'):p.screenshot(path=os.path.join(os.environ['SNAPS'],f'{width}-{name}.png'))
        p.locator('#on-name').fill('Mobile QA');p.locator('#on-age').fill('26')
        assert ctrl('obGoal','[aria-pressed=true]').count()==1
        for i in range(6):
            audit('onboarding-'+str(i+1))
            if i>=1:
                back=ctrl('obPrev');assert back.evaluate('e=>e.scrollWidth<=e.clientWidth+1&&getComputedStyle(e).whiteSpace==="nowrap"')
            if i==3:
                photo=p.get_by_label('Carica foto prima');photo.focus();assert photo.evaluate('e=>document.activeElement===e')
            click('obNext')
        # Tab focus stays out of the inactive page while a dialog is open.
        click('settings');assert p.locator('#screen').evaluate('e=>e.inert')
        assert p.locator('#sheetTitle').evaluate('e=>document.activeElement===e')
        p.keyboard.press('Tab');assert p.get_by_role('button',name='Chiudi').evaluate('e=>document.activeElement===e')
        audit('settings');click('ios217Open');audit('diagnostic');click('close');assert not p.locator('#screen').evaluate('e=>e.inert')
        click('settings');click('fxOpen','[data-id="Records"]');audit('records');assert 'Nessun record disponibile' in p.inner_text('.sheet-body');click('close')
        p.locator('[data-id=Heat]').first.click();audit('muscle');click('rankedMuscle','[data-id="Petto"]');audit('muscle-detail');click('close')
        click('tab','[data-id="allenamento"]');click('gymMinutes','[data-n="30"]');click('gymGenerate');click('gymWeek');click('gymViewDay','[data-n="1"]');audit('workout-plan')
        assert p.get_by_role('button',name='Modifica scheda').count()==1
        click('startWorkout');seen=set()
        for _ in range(90):
            if ctrl('saveWorkout').is_visible():audit('summary');break
            if ctrl('skipRest').is_visible():
                if 'rest' not in seen:
                    audit('rest');pause=p.get_by_role('button',name='Metti in pausa il recupero');assert pause.bounding_box()['width']>=44;pause.click();p.get_by_role('button',name='Riprendi recupero').click();seen.add('rest')
                click('skipRest')
            elif ctrl('cardioToggle').is_visible():
                if 'cardio' not in seen:audit('cardio');seen.add('cardio')
                click('cardioToggle');p.wait_for_timeout(1100);click('cardioDone')
            else:
                if 'set' not in seen:
                    audit('set');assert p.get_by_role('button',name='Aumenta ripetizioni').count()==1;seen.add('set')
                click('doneSet')
        assert {'cardio','rest','set'}<=seen and ctrl('saveWorkout').is_visible()
        # Verify the WebView-friendly viewport does not disable browser pinch zoom.
        cdp=p.context.new_cdp_session(p)
        cdp.send('Emulation.setPageScaleFactor',{'pageScaleFactor':1.5})
        assert p.evaluate('visualViewport.scale')==1.5
        cdp.send('Emulation.setPageScaleFactor',{'pageScaleFactor':1})
        assert not errors,errors
        print('PASS deep controls, focus/inert, no horizontal overflow:',width,scheme)
        p.close()
