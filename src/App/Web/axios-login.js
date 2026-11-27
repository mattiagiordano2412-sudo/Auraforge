(c)=>{
 const visible=e=>{const r=e.getClientRects(),s=getComputedStyle(e);return r.length>0&&s.visibility!=='hidden'&&s.display!=='none'&&!e.disabled;};
 const norm=x=>String(x??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/\s+/g,' ').trim();
 const desc=e=>norm([e.placeholder,e.name,e.id,e.getAttribute('aria-label'),e.autocomplete,...Array.from(e.labels||[]).map(l=>l.textContent)].filter(Boolean).join(' '));
 const inputs=Array.from(document.querySelectorAll('input')).filter(visible);
 const pw=inputs.find(e=>e.type==='password'&&!e.readOnly);
 if(!pw)return 'password-field-missing';
 const group=pw.form||document;
 const scoped=Array.from(group.querySelectorAll('input')).filter(visible);
 const text=scoped.filter(e=>['text','email','tel','number',''].includes(e.type)&&e!==pw);
 const rank=(list,score)=>list.map(e=>[e,score(desc(e))]).filter(x=>x[1]>0).sort((a,b)=>b[1]-a[1])[0]?.[0];
 const cf=rank(text,d=>/cf istituto|cf cliente|codice fiscale|customer.?id/.test(d)?100:/istituto|codice.?scuola|cliente|fiscale|(?:^|[\s_])cf(?:$|[\s_])/.test(d)?60:0)||(text.length===2?text[0]:null);
 const user=rank(text.filter(e=>e!==cf&&!e.readOnly),d=>/codice utente|username|user.?name|mail personale/.test(d)?100:/utente|email|mail|user/.test(d)?60:0)||(text.filter(e=>e!==cf&&!e.readOnly).length===1?text.find(e=>e!==cf&&!e.readOnly):null);
 if(!cf||!user)return 'login-fields-not-recognized';
 const controls=Array.from(group.querySelectorAll('a,button,input[type=submit],input[type=button],[role=button],[onclick]')).filter(visible);
 const label=e=>norm([e.innerText,e.value,e.getAttribute('aria-label'),e.getAttribute('title')].filter(Boolean).join(' '));
 let btn=controls.find(e=>/accedi con axios/.test(label(e)))||controls.find(e=>/^(?:login|accedi|entra)$/.test(label(e))&&!/spid|cie/.test(label(e)));
 if(!btn)return 'login-button-missing';
 if(cf.readOnly&&norm(cf.value)!==norm(c.school))return 'school-field-mismatch';
 for(const [el,value] of [[cf,c.school],[user,c.user],[pw,c.password]]){
  if(!value)return 'missing-credentials';
  if(el.readOnly)continue;
  const setter=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value')?.set;
  if(setter)setter.call(el,value);else el.value=value;
  el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));
 }
 btn.click();return 'submitted';
}
