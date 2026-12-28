const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const context = {window:{}, atob, btoa};
for (const name of ['nutrition','ranked']) {
    vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../App/Web/auraforge-'+name+'.js'),'utf8'), context);
}
const {ForgeNutrition:nutrition, ForgeRanked:ranked}=context.window;
const shorthand = s => nutrition.exactMeal(s);
assert.equal(shorthand('150 g di petto di pollo cotto e 80 g di riso bianco cotto').kcal,351.5);
assert.equal(shorthand('80 g di riso bianco crudo').kcal,292);
assert.equal(shorthand('80 g di riso bianco cotto').kcal,104);
assert.equal(shorthand('80 g di riso'),null);

const label = nutrition.normalizeMeal({items:[{name:'riso bianco cotto',grams:80,source:'label',per100:{kcal:150,protein:3,carbs:32,fat:1}}]});
assert.equal(label.kcal,120);
assert.equal(label.items[0].source,'label');
assert.equal(nutrition.totals([nutrition.scale(label.items[0],110)]).kcal,165);
assert.equal(nutrition.normalizeMeal({items:[{name:'Test',grams:100,per100:{kcal:80,protein:null,carbs:20,fat:0}}]}),null);
assert.equal(nutrition.normalizeMeal({items:[{name:'Test',grams:100,per100:{kcal:0,protein:15,carbs:20,fat:0}}]}),null);
assert.equal(nutrition.normalizeMeal({items:[{name:'Test',grams:100,per100:{kcal:90,protein:0,carbs:5,fat:0,alcohol:10}}]}).kcal,90);

const raw={is_food:true,dish_name:'Riso',items:[{name:'riso bianco cotto',grams:80,per100:{kcal:130,protein:2.69,carbs:28.17,fat:.28}}]};
assert.equal(nutrition.normalizeMeal(raw,true).kcal,104);
assert.equal(nutrition.normalizeMeal({...raw,is_food:undefined},true),null);
assert.equal(nutrition.normalizeMeal({...raw,is_food:false},true),null);
assert.equal(nutrition.normalizeMeal({...raw,items:[{name:'Riso',grams:80,kcal:104,protein:2,carbs:20,fat:0}]},true),null);
assert.equal(nutrition.normalizeMeal({...raw,items:[{name:{text:'Riso'},grams:80,per100:raw.items[0].per100}]},true),null);
assert.equal(nutrition.normalizeMeal({...raw,items:[{...raw.items[0],grams:.01}]},true),null);
for(const value of ['',-1,'Infinity','1e20',null])assert.equal(nutrition.manualMeal({name:'Test',kcal:value,protein:0,carbs:0,fat:0}),null);
assert.equal(nutrition.manualMeal({name:'',kcal:0,protein:0,carbs:0,fat:0}),null);
assert.equal(nutrition.manualMeal({name:'Tisana',kcal:0,protein:0,carbs:0,fat:0}).kcal,0);

const start='2026-03-26', end='2026-04-01', now=Date.parse('2026-03-30T12:00:00Z');
const challenge={id:'challenge-1234567', owner:'player-123456789', start,end};
const peer='player-987654321';
const code=ranked.encode(challenge,peer,3,now);
assert.equal(ranked.decode(code,now).sessions,3);
assert.equal(ranked.decode(code,now).player,peer);
assert.equal(ranked.decode(ranked.encode(challenge,peer,8,now),now),null);
assert.equal(ranked.decode(ranked.encode({...challenge,start:'2026-02-30'},peer,3,now),now),null);
assert.equal(ranked.decode(ranked.encode(challenge,peer,3,now+3600000),now),null);
assert.equal(ranked.decode('AFR1.invalid',now),null);

const setsLogged=[{exercise:'Panca piana',reps:8}];
const archive=[
    {localDate:start,setsLogged},{localDate:start,setsLogged},
    {localDate:'2026-03-27',setsLogged:[{exercise:'Tapis roulant',reps:300}]},
    {localDate:'2026-03-28',setsLogged:[{exercise:'Panca piana',reps:0}]},
    {localDate:end,setsLogged},{localDate:'2026-04-02',setsLogged}
];
assert.equal(ranked.trainingDays(archive,start,end,name=>name==='Tapis roulant',()=>''),2);
console.log('NUTRITION_AND_RANKED_REGRESSION_OK');
