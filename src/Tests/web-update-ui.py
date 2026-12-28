from pathlib import Path
from playwright.sync_api import sync_playwright
import os
with sync_playwright() as pw:
 b=pw.chromium.launch(**({'executable_path':os.environ['CHROMIUM']} if os.getenv('CHROMIUM') else {}),args=['--no-sandbox'])
 p=b.new_page(viewport={'width':402,'height':778},is_mobile=True,reduced_motion='reduce')
 errors=[];p.on('pageerror',lambda e: errors.append(str(e)))
 p.route('https://**/*',lambda r:r.abort())
 p.add_init_script("""window.__forgeUpdater=true;window.__forgeState=JSON.stringify({schema:1,onboardingCompleted:true,name:'QA',profile:{name:'QA',age:25},targets:{kcal:2100},meals:[],settings:{autoSteps:false}});window.__updateFixture={state:'available',version:'2.4.1',build:83,latestVersion:'2.4.2',latestBuild:84};window.__updateCalls=[];Object.defineProperty(window,'webkit',{value:{messageHandlers:{forge:{postMessage:async m=>{window.__updateCalls.push(m.type);if(m.type==='appUpdateCheck')return window.__updateFixture;if(m.type==='appUpdateInstall')throw Error('offline');if(m.type==='axiosDiagnostics')return {linked:false,credentialsSaved:false};return true;}}}}});""")
 p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
 p.locator('[data-a=settings]').first.click()
 row=p.locator('[data-a=afAppUpdate]')
 row.wait_for();p.wait_for_function("document.querySelector('[data-a=afAppUpdate]')?.dataset.updateState==='available'")
 assert row.locator('.red').count()==1
 row.click()
 p.wait_for_function("window.__updateCalls.includes('appUpdateInstall')")
 p.wait_for_function("document.querySelector('[data-a=afAppUpdate]')?.dataset.updateState==='error'")
 assert row.locator('.neutral').count()==1
 p.evaluate("window.__updateFixture={state:'current',version:'2.4.1',build:83}")
 row.click();p.wait_for_function("document.querySelector('[data-a=afAppUpdate]')?.dataset.updateState==='current'")
 assert row.locator('.green').count()==1
 assert not errors,errors
 b.close()
 print('WEB_UPDATE_UI_OK red, failed install, gray, verified green')
