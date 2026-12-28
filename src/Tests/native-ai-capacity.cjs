const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const web=path.join(__dirname,'../App/Web');
const sandbox={window:{}};
vm.runInNewContext(fs.readFileSync(path.join(web,'auraforge-coach.js'),'utf8'),sandbox);
const source=fs.readFileSync(path.join(web,'index.html'),'utf8');
const provider=source.slice(source.indexOf('async function callGroqAPI'),source.indexOf('function parseAIJson'));
const coach=source.slice(source.indexOf('async function coachRequest'),source.indexOf('function lifePhotoChange'));
const ok={status:200,data:{choices:[{finish_reason:'stop',message:{content:'Risposta valida.'}}]}};
const compact=async(error)=>{
  const requests=[];
  const mock={
    safety:sandbox.window.ForgeCoachSafety,
    s:{settings:{apiKey:'gsk_fixture'},profile:{}},navigator:{onLine:true},nativeForge:true,
    AbortController,DOMException,setTimeout,clearTimeout,
    coachWorkoutRead:()=>false,coachNorm:q=>q,
    lifeCoachContext:(_,budget)=>({budget,details:'x'.repeat(Math.floor(budget*.9))}),
    coachHistoryForRequest:()=>[],
    nativeCall:async(_,x)=>{requests.push(x.body);return requests.length===1||x.body.messages[0].content===requests[0].messages[0].content?error:ok;}
  };
  const call=vm.runInNewContext(provider+'\n'+coach+'\ncoachRequest',mock);
  const result=await call([{text:'Spiegami la materia'}],'Tutor','materia',{},[]);
  return {result,requests};
};
(async()=>{
  const fixed=await compact({status:400,data:{error:{code:'context_length_exceeded',message:'Richiesta AI troppo grande'}}});
  assert.equal(fixed.result.ok,true);
  assert.equal(fixed.requests.length,2);
  assert.equal(fixed.requests[1].model,fixed.requests[0].model);
  assert.ok(fixed.requests[1].messages[0].content.length<fixed.requests[0].messages[0].content.length/2);
  const legacy=await compact({status:400,data:{error:{message:'Risposta non valida (HTTP 400)'}}});
  assert.equal(legacy.result.ok,false); // both models receive the same oversized context, never compacted
  assert.equal(legacy.requests.length,2);
  assert.equal(legacy.requests[1].messages[0].content,legacy.requests[0].messages[0].content);
  const auth=await compact({status:401,data:{error:{message:'fixture-secret'}}});
  assert.equal(auth.result.ok,false);
  assert.equal(auth.requests.length,1);
  assert.equal(auth.result.error,'Accesso AI non autorizzato');
  console.log('NATIVE_AI_CAPACITY_OK compact retry on true capacity, old bridge reproduces untrimmed fallback, auth no retry and no leaked errors');
})().catch(e=>{console.error(e);process.exitCode=1;});
