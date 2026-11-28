/* AuraForge 73 — persistent, frame-driven dock. Original implementation.
   No DOM snapshots, no duplicated page, no style swap at gesture boundaries.
   References: Apple's shared glass identity; Kube convex bezel; live compositor.
*/
(() => {
  'use strict';
  const reduce=matchMedia('(prefers-reduced-motion: reduce)');
  const contrast=matchMedia('(prefers-reduced-transparency: reduce)');
  const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
  const states=new WeakMap();
  let current=null, serial=0;
  const S=(x)=>({p:x,v:0});
  const diagnostics={mounts:0,frames:0,gestures:0,commits:0,cancels:0,mode:'off',history:[]};
  // A real second-order spring with a stable substep even on a 30 Hz device.
  function step(s,target,dt,k,c){
    const n=Math.max(1,Math.ceil(dt/.008));const h=dt/n;
    for(let i=0;i<n;i++){s.v+=(k*(target-s.p)-c*s.v)*h;s.p+=s.v*h;}
  }
  function set(s,v){s.p=v;s.v=0;}
  function stop(d){if(d?.frame)cancelAnimationFrame(d.frame);if(d)d.frame=0;}
  function active(d){return d?.nav.isConnected&&document.documentElement.classList.contains('af-liquid-dock')&&!document.hidden&&!contrast.matches;}
  function tabRect(d,b){
    // offset geometry, not getBoundingClientRect of a pressed/scaled button.
    const x=b.offsetLeft+d.nav.clientLeft;const y=b.offsetTop+d.nav.clientTop;
    const w=b.offsetWidth,h=b.offsetHeight;
    return {x:x+w/2,y:y+h/2,w:Math.max(24,w-8),h:Math.max(28,h-8)};
  }
  function selected(d){return d.nav.querySelector('button[data-a="tab"].active');}
  function closest(d,x){return d.buttons.reduce((a,b)=>!a||Math.abs(tabRect(d,b).x-x)<Math.abs(tabRect(d,a).x-x)?b:a,null);}
  function preview(d,b){for(const btn of d.buttons)btn.classList.toggle('af-water-preview',!!b&&btn===b);}
  function settle(d,rect,immediate=false){
    d.target=rect;d.gesture=null;d.lastInput=0;preview(d,null);
    if(immediate||reduce.matches||!active(d)){stop(d);set(d.left,rect.x-rect.w/2);set(d.right,rect.x+rect.w/2);set(d.height,rect.h);set(d.bias,0);paint(d);return;}
    wake(d);
  }
  function paint(d){
    if(!d.target)return;
    const base=d.target;
    let w=clamp(d.right.p-d.left.p,base.w*.82,Math.min(d.nav.clientWidth-6,base.w*2.0));
    let x=clamp((d.left.p+d.right.p)/2,w/2+3,d.nav.clientWidth-w/2-3);
    let h=clamp(d.height.p,base.h*.62,base.h*1.14);
    let b=clamp(d.bias.p,-.30,.30);const edge=Math.min(w/2,h/2);
    const l=edge*(1+b),r=edge*(1-b);
    const y=base.y-h/2;
    d.lens.style.setProperty('--water-x',`${(x-w/2).toFixed(2)}px`);
    d.lens.style.setProperty('--water-y',`${y.toFixed(2)}px`);
    d.lens.style.setProperty('--water-w',`${w.toFixed(2)}px`);
    d.lens.style.setProperty('--water-h',`${h.toFixed(2)}px`);
    // Same silhouette/material every frame; rounded caps evolve continuously.
    d.lens.style.setProperty('--water-radius',`${l.toFixed(2)}px ${r.toFixed(2)}px ${r.toFixed(2)}px ${l.toFixed(2)}px / ${edge.toFixed(2)}px`);
    d.lens.style.setProperty('--water-shine',`${clamp(50+b*100,15,85).toFixed(1)}%`);
    d.lens.style.setProperty('--water-strain',String(clamp((w/base.w-1)*1.2,0,1)));
    d.lens.dataset.waterId=String(d.id);
    d.geometry={x,y,w,h,b,left:x-w/2};
    diagnostics.frames++;
    if(d.record){diagnostics.history.push([Math.round(performance.now()),x,w,h,b]);if(diagnostics.history.length>360)diagnostics.history.shift();}
  }
  function wake(d){if(!d.frame&&active(d)){d.last=0;d.frame=requestAnimationFrame(t=>tick(d,t));}}
  function tick(d,t){
    d.frame=0;if(!active(d))return;
    const dt=d.last?clamp((t-d.last)/1000,.001,.034):1/60;d.last=t;
    const r=d.target,g=d.gesture;
    let tx=r.x,stretch=0,bias=0;
    // The leading edge responds first, the trailing edge lags. The resulting
    // shape is generated continuously, not selected from alternate styles.
    if(g&&g.moved){
      tx=clamp(g.x,g.first,g.last);const v=g.v*Math.exp(-Math.max(0,t-g.time)/95);
      stretch=clamp(.13+Math.abs(v)/1250+Math.abs(tx-(d.left.p+d.right.p)/2)/130,0,.82);
      bias=clamp(v/2000,-.24,.24);
    }else{
      const v=(d.left.v+d.right.v)/2;
      stretch=clamp(Math.abs(v)/1300,0,.62);bias=clamp(v/2600,-.23,.23);
    }
    let targetW=r.w*(1+stretch), targetH=r.h/Math.pow(1+stretch,.67);
    const cx=clamp(tx,targetW/2+3,d.nav.clientWidth-targetW/2-3);
    const movingRight=tx>=(d.left.p+d.right.p)/2;
    const fast=g?420:265,slow=g?230:165;
    step(d.left,cx-targetW/2,dt,movingRight?slow:fast,g?27:21);
    step(d.right,cx+targetW/2,dt,movingRight?fast:slow,g?29:23);
    step(d.height,targetH,dt,290,26);step(d.bias,bias,dt,270,25);
    paint(d);
    const e=Math.max(Math.abs(d.left.p-(r.x-r.w/2)),Math.abs(d.right.p-(r.x+r.w/2)),Math.abs(d.height.p-r.h));
    const vel=Math.max(Math.abs(d.left.v),Math.abs(d.right.v),Math.abs(d.height.v),Math.abs(d.bias.v)*10);
    if(!g&&e<.24&&vel<2&&Math.abs(d.bias.p)<.004){set(d.left,r.x-r.w/2);set(d.right,r.x+r.w/2);set(d.height,r.h);set(d.bias,0);paint(d);d.record=false;return;}
    d.frame=requestAnimationFrame(next=>tick(d,next));
  }
  function refresh(d,force=false){
    if(!d.nav.isConnected)return;
    const b=selected(d);if(!b)return;
    const r=tabRect(d,b),changed=d.selected!==b.dataset.id;
    const sizeChanged=!d.target||Math.abs(r.w-d.target.w)>1||Math.abs(r.h-d.target.h)>1||Math.abs(r.y-d.target.y)>1;
    d.selected=b.dataset.id;
    if(!d.target||sizeChanged||force&&reduce.matches){settle(d,r,true);return;}
    if(changed){if(d.gesture?.moved){d.target=r;return;}d.record=true;settle(d,r);}
    else if(!d.gesture&&!d.frame&&Math.abs(r.x-d.target.x)>.5)settle(d,r,true);
  }
  function detach(d){if(!d)return;stop(d);d.resize?.disconnect();d.abort?.abort();preview(d,null);}
  function mount(nav){
    const lens=nav.querySelector('.af-nav-lens')||document.createElement('span');
    if(!lens.isConnected){lens.className='af-nav-lens';nav.prepend(lens);}
    lens.classList.add('af-water-lens');lens.setAttribute('aria-hidden','true');
    lens.querySelectorAll('.af-opt-crop').forEach(n=>n.remove());
    lens.getAnimations?.().forEach(a=>a.cancel());lens.removeAttribute('style');
    const buttons=Array.from(nav.querySelectorAll('button[data-a="tab"]'));
    const d={nav,lens,buttons,id:++serial,left:S(0),right:S(0),height:S(0),bias:S(0),selected:'',target:null,frame:0,last:0,gesture:null,record:false,abort:new AbortController(),suppressUntil:0};
    const signal=d.abort.signal;diagnostics.mounts++;states.set(nav,d);
    // Capture here, before the old application-wide press handlers. A tap
    // continues through the normal app action; a swipe commits exactly once.
    nav.addEventListener('pointerdown',e=>{
      if(!active(d)||!e.isPrimary||e.button!==0||d.gesture||!d.target)return;
      const button=e.target.closest('button[data-a="tab"]');if(!button)return;
      const b=nav.getBoundingClientRect(),x=e.clientX-b.left;
      d.gesture={id:e.pointerId,start:x,x,time:performance.now(),lastX:x,v:0,moved:false,first:tabRect(d,buttons[0]).x,last:tabRect(d,buttons.at(-1)).x};
      d.record=true;
    },{signal,passive:true});
    window.addEventListener('pointermove',e=>{
      const g=d.gesture;if(!g||g.id!==e.pointerId)return;
      const x=e.clientX-nav.getBoundingClientRect().left,now=performance.now();
      if(!g.moved&&Math.abs(x-g.start)<6)return;
      if(!g.moved){g.moved=true;diagnostics.gestures++;try{nav.setPointerCapture(e.pointerId);}catch{}}
      const v=(x-g.lastX)*1000/Math.max(8,now-g.time);
      g.v=clamp(g.v*.48+v*.52,-3000,3000);g.lastX=x;g.x=x;g.time=now;
      preview(d,closest(d,x));if(reduce.matches){const r=tabRect(d,closest(d,x));d.target=r;set(d.left,r.x-r.w/2);set(d.right,r.x+r.w/2);set(d.height,r.h);set(d.bias,0);paint(d);}else wake(d);
    },{signal,passive:true});
    function end(e,cancel){
      const g=d.gesture;if(!g||e&&g.id!==e.pointerId)return;
      d.gesture=null;
      if(g.moved){d.suppressUntil=performance.now()+350;try{if(nav.hasPointerCapture(g.id))nav.releasePointerCapture(g.id);}catch{}
        const b=cancel?selected(d):closest(d,g.x);preview(d,null);
        if(cancel)diagnostics.cancels++;else diagnostics.commits++;
        if(b){settle(d,tabRect(d,b));if(!cancel&&b!==selected(d)){d.suppressUntil=0;if(typeof window.forgeNativeDockSelect==='function')window.forgeNativeDockSelect(b.dataset.id);else b.click();d.suppressUntil=performance.now()+350;}}
      }else{const b=selected(d);if(b)settle(d,tabRect(d,b));}
    }
    window.addEventListener('pointerup',e=>end(e,false),{signal,passive:true,capture:true});
    window.addEventListener('pointercancel',e=>end(e,true),{signal,passive:true,capture:true});
    nav.addEventListener('lostpointercapture',e=>{if(e.target!==nav)return;const g=d.gesture;if(g?.moved)requestAnimationFrame(()=>{if(d.gesture===g&&!nav.hasPointerCapture(g.id))end(e,true);});},{signal,passive:true});
    // Browser may dispatch a click after a drag, particularly in WKWebView.
    nav.addEventListener('click',e=>{if(e.isTrusted&&performance.now()<d.suppressUntil){e.preventDefault();e.stopImmediatePropagation();}},{signal,capture:true});
    d.cancel=()=>end(null,true);
    if(window.ResizeObserver){d.resize=new ResizeObserver(()=>refresh(d));d.resize.observe(nav);}
    refresh(d,true);return d;
  }
  function nav(root){
    const n=root.querySelector('.nav');if(!n){detach(current);current=null;return;}
    if(current?.nav!==n){detach(current);current=mount(n);}
    else refresh(current);
    if(!active(current)){stop(current);const b=selected(current);if(b)settle(current,tabRect(current,b),true);}
    diagnostics.mode=active(current)?'live-compositor':'off';
  }
  // The existing app calls AuraMotion.nav after changes; replace just this
  // controller, leaving all other animation systems and functionality intact.
  if(window.AuraMotion){window.AuraMotion.nav=nav;window.AuraMotion.captureDockDrag=()=>{};}
  function reset(){if(!current)return;current.cancel?.();const b=selected(current);if(b)settle(current,tabRect(current,b),true);}
  reduce.addEventListener('change',reset);contrast.addEventListener('change',reset);
  document.addEventListener('visibilitychange',()=>{if(document.hidden){reset();stop(current);}else{const root=document.querySelector('#bottom');if(root)nav(root);}});
  window.AuraWater={nav,diagnostics:()=>({...diagnostics,history:diagnostics.history.slice(),geometry:current?.geometry||null,identity:current?.id||0,activeFrame:!!current?.frame,selected:current?.selected||'',drag:!!current?.gesture?.moved}),reset};
})();
