import fs from 'node:fs';
import path from 'node:path';
const mod=process.env.PROJECTWAR_MOD_ROOT||'E:/RustedWarfare_Reunion/mods/units';
const cache=new Map();
const PANEL_POINTS_PER_SOURCE_UNIT=100;
function nativeValues(file){
 if(typeof file!=='string')file='';
 if(cache.has(file))return cache.get(file);
 const target=path.join(mod,file||'');const text=file&&fs.existsSync(target)?fs.readFileSync(target,'utf8'):'';
 const values={};
 // Unit aliases inherit their base definition; do not invent fallback bonuses.
 cache.set(file,values);
 const imports=text.match(/copyFrom:\s*"""([\s\S]*?)"""/)?.[1]||'';
 for(const match of imports.matchAll(/ROOT:(Units\/BattleUnits\/[^,\s]+\.ini)/g))Object.assign(values,nativeValues(file.split('/')[0]+'/'+match[1]));
 for(const key of ['baseMoveSpeed','boostMoveSpeed','baseTurnSpeed']){
  const match=text.match(new RegExp('^'+key+'\\s*=\\s*([0-9.]+)','m'));if(match)values[key]=Number(match[1]);
 }
 cache.set(file,values);return values;
}
export function alignMobility(document){
 const native=nativeValues(document.originalMod?.file);
 function visit(value){
  if(!value||typeof value!=='object')return;
  if(value.mobility&&value.sourceStats&&value.mobility.units!=='mod_panel'){
   const m=value.mobility,s=value.sourceStats,n=value.id===document.id?native:{};
   const points=x=>{
    const [significand,exponent='0']=String(x).split('e');
    return Number(significand+'e'+(Number(exponent)+Math.log10(PANEL_POINTS_PER_SOURCE_UNIT)));
   };
   // Apply once at import. Already converted panel values stay directly editable.
   const ms=value.unitTags?.includes('MS')===true;
   m.moveSpeed=points(n.baseMoveSpeed??s.walkSpeed)+(ms?5:0);
   m.boostSpeed=points(n.boostMoveSpeed??s.boostSpeed)+(ms?45:0);
   m.moveRotateSpeed=points(n.baseTurnSpeed??s.turnSpeed)+(ms?25:0);
   m.boostRotateSpeed=m.moveRotateSpeed;m.units='mod_panel';
   for(const k of ['moveSpeed','boostSpeed','moveRotateSpeed'])if(!Number.isFinite(m[k]))throw Error('Missing native mobility for '+value.id);
   delete m.worldScale;delete m.boostStartForceSpeed;
  }
  Object.values(value).forEach(visit);
 }
 visit(document);return document;
}
