/* AuraForge Motion — vanilla WAAPI, no dependencies or continuous animation loops. */
(function(){
'use strict';
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const active=new WeakMap();
const ease='cubic-bezier(.22,.75,.25,1)', spring='cubic-bezier(.18,.86,.28,1.12)';
const allowed=()=>!reduce.matches&&!document.hidden;
const all=(root,selector)=>Array.from(root.querySelectorAll(selector));
function play(el,frames,duration=240,delay=0,easing=ease){
 if(!el||!allowed()||!el.animate)return null;
 active.get(el)?.cancel();
 const a=el.animate(frames,{duration,delay,easing,fill:'backwards'});
 active.set(el,a);
 a.onfinish=a.oncancel=()=>{if(active.get(el)===a)active.delete(el);};
 return a;
}
const tileSelector='.soft-stat,.soft-mission,.cardbtn,.mission-item,.gym-workout-entry,.macro>div,.camera,.card,.school-task,.tile';
function tiles(root){
 const seen=[];
 for(const el of all(root,tileSelector)){
  if(seen.some(parent=>parent.contains(el)))continue;
  const r=el.getBoundingClientRect();
  if(r.bottom<0||r.top>innerHeight||!r.width||!r.height)continue;
  seen.push(el);
  if(seen.length>=10)break;
 }
 return seen;
}
function entrance(root){
 if(!allowed())return;
 const items=tiles(root);
 if(!items.length)play(root.firstElementChild,[{opacity:.8,transform:'translateY(5px)'},{opacity:1,transform:'none'}],220);
 else items.forEach((el,i)=>play(el,[{opacity:.65,transform:'translateY(7px) scale(.99)'},{opacity:1,transform:'none'}],250,Math.min(i,6)*24,spring));
}
function values(root){
 return all(root,'.ringval .number,.stat-value,.aura-value,.macro .number,.food-macros .number,.home-stat .value').map(el=>el.textContent.trim());
}
function bars(root){return all(root,'.bar>i,.aura-bar>span').map(el=>parseFloat(el.style.width)||0);}
function numeric(oldText,newText){
 // Only animate simple localized integers; leave compound values, timers and rich markup alone.
 const pat=/^-?\d[\d.]*$/;
 if(!pat.test(oldText||'')||!pat.test(newText||''))return null;
 const a=Number(oldText.replace(/\./g,'')),b=Number(newText.replace(/\./g,''));
 return Number.isFinite(a)&&Number.isFinite(b)&&a!==b?[a,b]:null;
}
const counters=new WeakMap();
function animateValues(root,old){
 if(!allowed()||!old)return;
 all(root,'.bar>i,.aura-bar>span').forEach((el,i)=>{
  const end=parseFloat(el.style.width)||0,start=old.bars[i];
  if(Number.isFinite(start)&&start!==end&&end>0){
   play(el,[{transform:'scaleX('+start/end+')',transformOrigin:'left center'},{transform:'scaleX(1)',transformOrigin:'left center'}],390);
  }else if(Number.isFinite(start)&&start>0&&end===0){
   el.animate?.([{width:start+'%'},{width:'0%'}],{duration:300,easing:ease});
  }
 });
 all(root,'.ringval .number,.stat-value,.aura-value,.macro .number,.food-macros .number,.home-stat .value').forEach((el,i)=>{
  if(el.children.length)return;
  const target=el.textContent.trim(),pair=numeric(old.values[i],target);
  if(!pair)return;
  const token={};counters.set(el,token);let first=null;
  const step=t=>{
   if(!el.isConnected||counters.get(el)!==token)return;
   if(first===null)first=t;
   const p=Math.min(1,(t-first)/330);
   if(!allowed()||p===1){el.textContent=target;return;}
   const v=Math.round(pair[0]+(pair[1]-pair[0])*(1-Math.pow(1-p,3)));
   el.textContent=v.toLocaleString('it-IT');requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
 });
}
function before(root){return {values:values(root),bars:bars(root),speech:root.querySelector('.speech-text')?.textContent||'',tab:root.dataset.view};}
function after(root,previous,changed){
 if(changed)entrance(root);else animateValues(root,previous);
 const speech=root.querySelector('.speech-text');
 if(speech&&previous&&previous.speech!==speech.textContent)play(speech,[{opacity:.35},{opacity:1}],240);
 if(speech)speech.classList.toggle('af-pending',!!root.querySelector('.trainer-hero.thinking'));
}
let lastNavId='',lensRect=null;
function nav(root){
 const n=root.querySelector('.nav'),button=n?.querySelector('button.active');
 if(!n||!button){lastNavId='';lensRect=null;return;}
 if(!document.documentElement.classList.contains('af-glass')){n.querySelector('.af-nav-lens')?.remove();lastNavId='';lensRect=null;return;}
 const nr=n.getBoundingClientRect(),br=button.getBoundingClientRect();
 const next={x:br.left-nr.left+3,y:br.top-nr.top,w:Math.max(0,br.width-6),h:br.height};
 let lens=n.querySelector('.af-nav-lens');
 if(!lens){lens=document.createElement('span');lens.className='af-nav-lens';lens.setAttribute('aria-hidden','true');n.prepend(lens);}
 const start=lensRect||next;
 lens.style.width=next.w+'px';lens.style.height=next.h+'px';lens.style.transform='translate('+next.x+'px,'+next.y+'px)';
 const id=button.dataset.id||'';
 if(lastNavId&&id!==lastNavId&&allowed()){
  const dx=start.x-next.x,dy=start.y-next.y;
  play(lens,[{transform:'translate('+start.x+'px,'+start.y+'px) scaleX('+Math.max(.1,start.w/Math.max(1,next.w))+')'},{transform:'translate('+(next.x-dx*.07)+'px,'+next.y+'px) scaleX(1.08)',offset:.72},{transform:'translate('+next.x+'px,'+next.y+'px) scaleX(1)'}],300,0,ease);
 }
 lensRect=next;lastNavId=id;
}
function modalIn(root){
 const sheet=root.querySelector('.sheet'),overlay=root.querySelector('.overlay');
 if(!sheet||!overlay)return;
 play(overlay,[{opacity:.45},{opacity:1}],190);
 play(sheet,[{transform:'translateY(34px)'},{transform:'translateY(0)'}],290,0,spring);
}
function modalOut(root){
 const overlay=root.querySelector('.overlay');
 if(!overlay||!allowed())return;
 // Animate an inert visual copy after the real modal is removed; no delayed actions or input interception.
 const ghost=overlay.cloneNode(true);
 ghost.classList.add('af-modal-ghost');ghost.setAttribute('aria-hidden','true');ghost.inert=true;
 all(ghost,'[id]').forEach(el=>el.removeAttribute('id'));
 all(ghost,'input,button,select,textarea,a').forEach(el=>{el.tabIndex=-1;});
 const host=root.parentElement;if(!host)return;
 host.append(ghost);
 const sheet=ghost.querySelector('.sheet');
 play(sheet,[{transform:'translateY(0)'},{transform:'translateY(38px)'}],180);
 const a=play(ghost,[{opacity:1},{opacity:0}],190);
 if(a){a.finished.catch(()=>{}).finally(()=>ghost.remove());}else ghost.remove();
}
let pressed=null,pointer=null;
const selector='button,[data-a].cardbtn,[data-a].soft-stat,[data-a].mission-item';
function release(){if(!pressed)return;const el=pressed;pressed=null;pointer=null;el.classList.remove('af-pressed');if(el.isConnected&&allowed())play(el,[{transform:'scale(.975)'},{transform:'scale(1.012)',offset:.65},{transform:'scale(1)'}],210);}
function bind(root){
 root.addEventListener('pointerdown',e=>{
  const el=e.target.closest(selector);if(!el||el.disabled||el.closest('.drag-mascot,.soft-mascot')||e.button!==0)return;
  release();pressed=el;pointer=e.pointerId;el.classList.add('af-pressed');
 },{passive:true});
 for(const event of ['pointerup','pointercancel','lostpointercapture'])window.addEventListener(event,e=>{if(e.pointerId===pointer)release();},{passive:true});
 window.addEventListener('blur',release);
 document.addEventListener('visibilitychange',()=>{if(document.hidden)release();});
}
function theme(enabled){document.documentElement.classList.toggle('af-glass',enabled===true);}
function toast(root,reward=false){const el=root.firstElementChild;if(!el)return;play(el,reward?[{opacity:0,transform:'translateY(-8px) scale(.95)'},{opacity:1,transform:'translateY(1px) scale(1.015)',offset:.7},{opacity:1,transform:'none'}]:[{opacity:0,transform:'translateY(-6px)'},{opacity:1,transform:'none'}],reward?330:220,0,spring);}
window.AuraMotion={bind,before,after,nav,modalIn,modalOut,theme,toast};
})();