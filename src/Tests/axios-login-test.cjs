const fs=require('node:fs'),assert=require('node:assert/strict');
const source=fs.readFileSync('App/Web/axios-login.js','utf8');
class Input {constructor(type,placeholder,value='',readonly=false){Object.assign(this,{type,placeholder,name:'',id:'',autocomplete:'',labels:[],readOnly:readonly,disabled:false,_value:value,events:[]})}get value(){return this._value}set value(v){this._value=v}getClientRects(){return [1]}getAttribute(){return null}dispatchEvent(e){this.events.push(e.type)}}
const run=(opts={})=>{
 const cf=new Input('text','Inserire il CF Istituto/Cliente',opts.readonly?'12345678901':'',!!opts.readonly),u=new Input('text','Codice utente o mail personale'),p=new Input('password','Password'),hidden=new Input('password','Password reset');
 hidden.getClientRects=()=>[];
 const other=new Input('text','Inserire il CF Cliente');
 let clicked=0,wrong=0;
 const btn={innerText:'Accedi con Axios',value:'',getAttribute:()=>null,getClientRects:()=>[1],click:()=>clicked++};
 const spid={...btn,innerText:'Accedi con SPID/CIE',click:()=>wrong++};
 const fields=[cf,u,p,hidden,other];
 const doc={querySelectorAll:q=>q==='input'?fields:[spid,...(opts.noButton?[]:[btn])]};
 const f=new Function('document','getComputedStyle','HTMLInputElement','Event','return ('+source+')')(doc,()=>({visibility:'visible',display:'block'}),Input,class{constructor(type){this.type=type}});
 const result=f({school:opts.school||'12345678901',user:'000123',password:'synthetic-test'});
 return {result,clicked,wrong,cf,u,p,hidden};
};
let x=run();assert.equal(x.result,'submitted');assert.equal(x.clicked,1);assert.equal(x.wrong,0);assert.equal(x.cf.value,'12345678901');assert.equal(x.u.value,'000123');assert.equal(x.p.value,'synthetic-test');assert.equal(x.hidden.value,'');assert.deepEqual(x.p.events,['input','change']);
x=run({readonly:true});assert.equal(x.result,'submitted');
x=run({readonly:true,school:'99999999999'});assert.equal(x.result,'school-field-mismatch');assert.equal(x.clicked,0);
x=run({noButton:true});assert.equal(x.result,'login-button-missing');assert.equal(x.wrong,0);
console.log('AXIOS_DIRECT_LOGIN_FIXTURE_OK');
