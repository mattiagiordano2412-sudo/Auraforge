"""Synthetic DOM and real entry point: preserve edits only on same view/default values."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=b.new_page(viewport={'width':393,'height':852},is_mobile=True,reduced_motion='reduce')
    p.route('https://**/*',lambda r:r.abort())
    p.goto((Path(__file__).resolve().parents[1]/'App/Web/index.html').as_uri())
    assert p.evaluate("""() => {
      const c=document.createElement('section');document.body.append(c);
      c.innerHTML='<input id="example" value="baseline"><input id="secret" type="password"><select id="choice"><option value="a">A</option><option value="b">B</option></select>';
      const e=c.querySelector('#example');e.value='my draft';e.focus();e.setSelectionRange(2,5);
      c.querySelector('#secret').value='fixture only';c.querySelector('#choice').value='b';
      const snapshot=ForgeUIState.capture(c);
      c.innerHTML='<input id="example" value="baseline"><input id="secret" type="password"><select id="choice"><option value="a">A</option><option value="b">B</option></select>';
      ForgeUIState.restore(c,snapshot);const n=c.querySelector('#example');
      const preserved=n.value==='my draft'&&n===document.activeElement&&n.selectionStart===2&&n.selectionEnd===5&&c.querySelector('#secret').value===''&&c.querySelector('#choice').value==='b';
      c.innerHTML='<input id="example" value="provider result">';
      ForgeUIState.restore(c,snapshot);const replacement=c.querySelector('#example').value==='provider result';
      c.remove();return preserved&&replacement;
    }""")
    b.close()
    print('UI_DRAFTS_OK same default preserves draft/caret/selection, changed model wins, password not retained')
