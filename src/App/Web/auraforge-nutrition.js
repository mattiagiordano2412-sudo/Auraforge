/* Reference values per 100 g of edible food, rounded from USDA FoodData Central generic entries. */
(() => {
  'use strict';
  const macros = ['kcal', 'protein', 'carbs', 'fat'];
  const reference = {
    'riso bianco cotto': [130, 2.69, 28.17, .28],
    'riso bianco crudo': [365, 7.13, 80, .66],
    'pasta cotta': [158, 5.8, 30.86, .93],
    'pasta secca': [371, 13.04, 74.67, 1.51],
    'petto di pollo cotto': [165, 31.02, 0, 3.57],
    'petto di pollo crudo': [120, 22.5, 0, 2.62],
    'uovo sodo': [155, 12.58, 1.12, 10.61],
    'patate bollite': [87, 1.87, 20.13, .1],
    'banana': [89, 1.09, 22.84, .33],
    'mela con buccia': [52, .26, 13.81, .17],
    'olio di oliva': [884, 0, 0, 100],
    'olio extravergine di oliva': [884, 0, 0, 100]
  };
  const clean = text => String(text ?? '').toLowerCase().normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '').replace(/[’']/g, ' ').replace(/\s+/g, ' ').trim();

  function referenceFor(name) {
    const key = clean(name).replace(/olio (?:extra vergine|evo)(?: di oliva)?$/, 'olio extravergine di oliva')
      .replace(/olio d oliva$/, 'olio di oliva').replace(/uova sode$/, 'uovo sodo');
    return Object.hasOwn(reference, key) ? reference[key] : null;
  }

  function number(value) {
    if (typeof value === 'string' && /^\d+(?:[.,]\d+)?$/.test(value.trim())) return Number(value.replace(',', '.'));
    return typeof value === 'number' ? value : NaN;
  }

  function scale(item, grams) {
    const ratio = grams / item.grams;
    return {...item, grams, ...Object.fromEntries(macros.map(key => [key, item[key] * ratio]))};
  }

  function normalizeItem(value, provider=false) {
    if(!value||typeof value!=='object'||Array.isArray(value)||typeof value.name!=='string')return null;
    const name = value.name.trim().slice(0, 80);
    const grams = number(value?.grams);
    if (!name || !Number.isFinite(grams) || grams < .1 || grams > 5000) return null;
    const labelGiven = value.source === 'label';
    const match = labelGiven ? null : referenceFor(name);
    const per100 = value.per100;
    // Provider schema is explicitly per 100 g; never silently infer units from top-level numbers.
    if(provider&&(!per100||typeof per100!=='object'||Array.isArray(per100)||macros.some(k=>!Number.isFinite(number(per100[k])))))return null;
    const entries = match ?? macros.map(key => number((per100 ?? value)[key]) * (per100 ? 1 : 100 / grams));
    const [kcal, protein, carbs, fat] = entries;
    if (entries.some(v => !Number.isFinite(v) || v < 0) || kcal > 920 || protein + carbs + fat > 103) return null;
    const fiber = number(per100?.fiber);
    const alcohol = number(per100?.alcohol);
    const alcoholEnergy = Number.isFinite(alcohol) && alcohol >= 0 && alcohol <= 80 ? alcohol * 7 : 0;
    const macroEnergy = protein * 4 + carbs * 4 + fat * 9 + alcoholEnergy;
    const lowEnergy = macroEnergy - (Number.isFinite(fiber) && fiber >= 0 && fiber <= carbs ? fiber * 4 : carbs * 2);
    if (!match && (kcal < lowEnergy * .8 - 7 || kcal > macroEnergy * 1.28 + 22)) return null;
    return scale({name, grams:100, kcal, protein, carbs, fat, source:match?'reference':labelGiven?'label':'estimate'}, grams);
  }

  function totals(items) {
    return Object.fromEntries(macros.map(key => [key, Math.round(items.reduce((sum, i) => sum + i[key], 0) * 10) / 10]));
  }

  function normalizeMeal(data, provider=false) {
    if (!data || typeof data!=='object'||Array.isArray(data)||provider&&data.is_food!==true||data.is_food === false || !Array.isArray(data.items) || !data.items.length || data.items.length > 30) return null;
    const items = data.items.map(item=>normalizeItem(item,provider));
    if (items.some(item => !item)) return null;
    const sum = totals(items);
    if (sum.kcal > 10000||items.reduce((sum,i)=>sum+i.grams,0)>10000) return null;
    const name=typeof data.dish_name==='string'&&data.dish_name.trim()?data.dish_name.trim():items.map(i=>i.name).join(', ');
    return {name:name.slice(0,85), items, emoji:'🍽️', estimated:true, ...sum};
  }

  function manualMeal(value){
    const name=typeof value?.name==='string'?value.name.trim():'';
    if(!name||name.length>100)return null;
    const amounts=macros.map(k=>number(value[k]));
    if(amounts.some((v,i)=>!Number.isFinite(v)||v<0||v>(i===0?10000:2000)))return null;
    const [kcal,protein,carbs,fat]=amounts;
    if(kcal===0&&protein+carbs+fat>0)return null;
    return {name,kcal:Math.round(kcal),protein:Math.round(protein*10)/10,carbs:Math.round(carbs*10)/10,fat:Math.round(fat*10)/10};
  }
  function exactMeal(description) {
    const text = clean(description).replace(/^(?:ho mangiato|ho bevuto|registra(?: il pasto)?[: ]+)\s*/, '');
    const ingredients = text.split(/\s+(?:e|con)\s+|\s*;\s*|,\s+(?=\d)/);
    const items = ingredients.map(part => {
      const match = part.match(/^(\d+(?:[.,]\d+)?)\s*(?:g|grammi)\s*(?:di\s+)?(.+)$/);
      return match && referenceFor(match[2]) ? {name:match[2], grams:number(match[1])} : null;
    });
    return items.some(item => !item) ? null : normalizeMeal({items});
  }

  window.ForgeNutrition = {macros, normalizeMeal, scale, totals, exactMeal, manualMeal};
})();
