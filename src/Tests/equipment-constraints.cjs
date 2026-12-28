const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const web=path.join(__dirname,'../App/Web');
const sandbox={window:{},s:{profile:{equipment:'',age:25,experience:'intermedio',difficulty:'intermedio'},workoutArchive:[]}};
vm.runInNewContext(fs.readFileSync(path.join(web,'auraforge-coach.js'),'utf8'),sandbox);
sandbox.safety=sandbox.window.ForgeCoachSafety;
const html=fs.readFileSync(path.join(web,'index.html'),'utf8');
const read=(start,end)=>html.slice(html.indexOf(start),html.indexOf(end,html.indexOf(start)));
vm.runInNewContext(read('function normEx(', 'function cardioExercise(')+'\n'+read('function coachCatalog(', '// Coach weekly focus engine'),sandbox);
const catalog=equipment=>{sandbox.s.profile.equipment=equipment;return sandbox.coachCatalog({place:'casa'});};
assert(!catalog('senza manubri').includes('Curl manubri'),'negated dumbbells must not add dumbbell exercises');
assert(!catalog('solo kettlebell').includes('Curl manubri'),'kettlebell is not a pair of dumbbells');
assert(!catalog('niente tapis roulant e cyclette').includes('Tapis roulant'));
assert(!catalog('niente tapis roulant e cyclette').includes('Cyclette'));
assert(!catalog('Manubri non disponibili').includes('Curl manubri'));
assert(catalog('manubri 2 kg, niente cyclette').includes('Curl manubri'));
assert(!catalog('manubri 2 kg, niente cyclette').includes('Cyclette'));
assert(catalog('senza manubri ma tapis roulant').includes('Tapis roulant'));
assert(catalog('dumbbells, cyclette').includes('Curl manubri'));
assert(catalog('dumbbells, cyclette').includes('Cyclette'));
assert(!catalog('').includes('Curl manubri'));
assert(!catalog('bicicletta da strada').includes('Cyclette'));

Object.assign(sandbox,{GYM_DAYS:[['Lu',1],['Ma',2],['Me',3],['Gi',4],['Ve',5],['Sa',6],['Do',0]],exerciseMuscles:()=>['Petto'],isTimed:()=>false,isBodyweight:()=>false});
vm.runInNewContext(read('function cardioExercise(', 'function matchEx(')+'\n'+read('function sessionSeconds(', 'function gymCalendar(')+'\n'+read('function restLocalOps219(', 'function verifyRestOps219('),sandbox);
for(const equipment of ['senza manubri','solo kettlebell','manubri 2 kg']){
  sandbox.s.profile.equipment=equipment;
  const plan=sandbox.makeGymPlan({place:'casa',days:[1,3],minutes:55,focus:'full'});
  const names=Object.values(plan.daysMap).filter(Boolean).flatMap(d=>d.ex.map(x=>x.name));
  const local=sandbox.restLocalOps219({text:'metti curl manubri martedi',days:[2],free:[2]},plan,sandbox.s.profile);
  const supported=equipment==='manubri 2 kg';
  assert.equal(names.some(x=>/manubr|goblet/i.test(x)),supported);
  assert.equal(!!local,supported);
}
console.log('EQUIPMENT_CONSTRAINTS_OK absent, negated, positive, distinct and mixed declarations; actual catalog/plan/rest-operation functions');
