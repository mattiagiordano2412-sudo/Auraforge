const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const root = path.join(__dirname, '../App/Web');
const sandbox = {window:{}};
vm.runInNewContext(fs.readFileSync(path.join(root,'auraforge-coach.js'),'utf8'),sandbox);
const {ForgeCoachSafety:c, ForgeCoachCommands:d} = sandbox.window;
const normalize = x=>x.trim().toLowerCase();
for(const q of ['non aggiungere il pasto','domani ho palestra','se ho camminato','ho corso?','potrei correre'])assert(c.noWrite(q));
assert(!c.noWrite('Ho corso 20 minuti'));
assert.equal(d.findUnique([{v:'Storia antica'},{v:'Storia romana'}],'Storia',normalize,x=>x.v),null);
const state={settings:{memoryConsent:true},profile:{equipment:'manubri'},trainerMemories:[
    {text:'Preferisco i manubri'}, {text:'Preferisco i manubri'}, {text:'password manubri'},
    ...Array.from({length:25},(_,i)=>({text:'Teatro '+i}))
]};
assert.equal(c.memories(state,'manubri',normalize,true).join(),'Preferisco i manubri');
state.settings.memoryConsent=false;
assert.equal(c.memories(state,'manubri',normalize,true).length,0);
state.workoutArchive=[{setsLogged:[{exercise:'Panca',reps:8,weight:33},{exercise:'Panca',reps:6,weight:35}]}];
const ctx=c.training(state);
assert(ctx.mancanti.includes('limitazioni'));
assert.equal(ctx.ultimeSedute[0].esercizi[0].serie,2);
assert.equal(ctx.ultimeSedute[0].esercizi[0].ultimoKg,35);
const payload=(reason,content)=>({choices:[{finish_reason:reason,message:{content}}]});
for(const r of ['length','content_filter','tool_calls',undefined])assert.equal(c.provider(payload(r,'{}'),true),null);
for(const s of ['{','Error {}','[]','null'])assert.equal(c.provider(payload('stop',s),true),null);
assert.equal(c.provider(payload('stop','{}'),true),'{}');
const valid={op:'update',day:2,exerciseName:'Panca',changes:{sets:3}};
const patch=op=>c.patch({actions:[{type:'plan_patch',ops:[op]}]});
assert.equal(patch(valid)[0],valid);
for(const op of [{...valid,day:9},{...valid,changes:{sets:'3'}},{...valid,changes:{sets:9}},{...valid,changes:{weight:99}},{op:'erase',day:3}])assert.throws(()=>patch(op));
assert.throws(()=>c.patch({actions:[{type:'log_meal'}]}));
const source=fs.readFileSync(path.join(root,'index.html'),'utf8');
const body=source.slice(source.indexOf('async function callGroqAPI'),source.indexOf('function parseAIJson'));
async function main(){
    let calls=0;
    const mock={s:{settings:{apiKey:'gsk_fixture'}}, navigator:{onLine:true}, nativeForge:true, safety:c,
        AbortController, DOMException, setTimeout, clearTimeout, nativeCall:async()=>{calls++;return {status:401,data:{error:{message:'fixture-secret'}}}}};
    const call=vm.runInNewContext(body+';callGroqAPI',mock);
    const auth=await call([{text:'q'}],'prompt');
    assert.equal(auth.status,401);
    assert(!auth.error.includes('fixture-secret'));
    assert.equal(calls,1);
    mock.nativeCall=async()=>{calls++;return {status:503,data:{}}};
    await call([{text:'q'}],'prompt');
    assert.equal(calls,3);
    mock.nativeCall=()=>new Promise(()=>{});
    const timeout=await call([{text:'q'}],'prompt',false,[],Date.now()+650);
    assert.equal(timeout.ok,false);
    assert.match(timeout.error,/scaduto/);
    console.log('COACH_GUARDS_OK consent, precision, missing data, patches, truncated JSON, auth, provider retry bound, native deadline');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
