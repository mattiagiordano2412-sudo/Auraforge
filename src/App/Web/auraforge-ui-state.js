/* Preserve unsaved field edits and caret when the same view is re-rendered.
   Do not carry drafts into another route, or override deliberately changed model values. */
(function(root){
  'use strict';
  function fields(container){
    return [...container.querySelectorAll('input[id],textarea[id],select[id]')].filter(e=>
      !['password','file','hidden','button','submit','reset','radio'].includes(e.type)&&e.id!=='chatInput');
  }
  function defaultValue(e){
    if(e.type==='checkbox')return e.defaultChecked;
    if(e.tagName==='SELECT'){
      const option=[...e.options].find(o=>o.defaultSelected)||e.options[0];
      return option?.value??'';
    }
    return e.defaultValue;
  }
  function currentValue(e){return e.type==='checkbox'?e.checked:e.value;}
  function capture(container){
    const active=container.ownerDocument.activeElement,rows=new Map();
    for(const e of fields(container)){
      const baseline=defaultValue(e),value=currentValue(e);
      if(value!==baseline||e===active){
        let start=null,end=null;
        if(e===active)try{start=e.selectionStart;end=e.selectionEnd;}catch{}
        rows.set(e.id,{tag:e.tagName,type:e.type,baseline,value,active:e===active,start,end});
      }
    }
    return rows;
  }
  function restore(container,rows){
    if(!rows?.size)return;
    for(const e of fields(container)){
      const old=rows.get(e.id);
      if(!old||old.tag!==e.tagName||old.type!==e.type)continue;
      if(old.baseline===defaultValue(e)){
        if(e.type==='checkbox')e.checked=old.value;
        else if(e.tagName!=='SELECT'||[...e.options].some(o=>o.value===old.value))e.value=old.value;
      }
      if(old.active&&!e.disabled&&e.getClientRects().length){
        try{
          e.focus({preventScroll:true});
          if(old.baseline===defaultValue(e)&&Number.isInteger(old.start)&&Number.isInteger(old.end)&&e.setSelectionRange)e.setSelectionRange(old.start,old.end);
        }catch{}
      }
    }
  }
  root.ForgeUIState={capture,restore};
})(window);
