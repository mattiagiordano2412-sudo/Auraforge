"""Mobile browser accessibility regressions (not a VoiceOver/device test)."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p = browser.new_page(viewport={'width':393,'height':852},is_mobile=True,has_touch=True,reduced_motion='reduce')
    p.route('https://**/*',lambda route:route.abort())
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    p.locator('#on-name').fill('Demo');p.locator('#on-age').fill('26')
    for _ in range(6):p.locator('[data-a=obNext]').first.click()
    for width,height in [(320,568),(393,852),(430,932)]:
        p.set_viewport_size(dict(width=width,height=height))
        for tab in ['allenamento','trainer','home']:
            p.locator('#bottom [data-id='+tab+']').click()
            assert p.locator('#screen').evaluate('e=>e.scrollWidth<=e.clientWidth+1')
            assert p.get_by_role('navigation',name='Navigazione principale').locator('[aria-current=page]').count()==1
            if tab=='allenamento':
                assert p.locator('.gym-visit').bounding_box()['height']>=44
            if tab=='trainer':
                assert p.get_by_role('button',name='Invia messaggio').count()==1
                assert p.get_by_role('textbox',name='Messaggio al trainer').count()==1
                assert p.locator('#chatInput').bounding_box()['height']>=44
                p.locator('#chatInput').focus()
                assert p.locator('#chatInput').evaluate('e=>getComputedStyle(e).outlineStyle')!='none'
    p.locator('[data-a=settings]').first.click()
    assert p.get_by_role('dialog').get_by_role('button',name='Chiudi').count()==1
    p.keyboard.press('Escape')
    assert p.get_by_role('dialog').count()==0
    assert not errors,errors
    print('PASS 3 viewport sizes; tab accessible name/current; gym timer touch target; trainer composer labels and focus; settings dialog dismiss.')
