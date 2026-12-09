import {readUnit,writeUnit} from './unit-resources.mjs';
import fs from 'node:fs';import path from 'node:path';
import {actorLocalPose} from 'file:///F:/ProjectWar/public/skeleton.js';
import {unitData} from 'file:///F:/ProjectWar/public/catalog.js';
const root=path.resolve(import.meta.dirname,'..'),original=JSON.parse(fs.readFileSync('F:/ProjectWar/public/assets/rgm79.json'));
let count=0;
for(const file of fs.readdirSync(root+'/data/units')){
 if(!file.endsWith('.json'))continue;
 const dest=root+'/data/units/'+file,data=readUnit(dest);
 for(const variant of data.variants){
  for(const transformed of [false,true]){
   const unit=transformed?variant.transformed?.unit:variant.unit;if(!unit||unit.vehicleController)continue;
   const actor={unitId:data.id,kit:variant.id,transformed,hp:unit.stats.hp,angle:0,clipStart:0,walkStart:0,locomotionStart:0,slot:0,lastShot:{},reloadSlot:0};
   const sample=extra=>actorLocalPose(original,{...actor,...extra},extra.time??1);
   const motion={left:sample({moveAngle:-Math.PI/2,moving:true,boosting:true}),right:sample({moveAngle:Math.PI/2,moving:true,boosting:true}),reload:[],switch:[]};
   for(let frame=0;frame<=30;frame++){const t=frame/30;motion.reload.push(sample({slot:1,reloadSlot:1,reloadStart:0,reload:1-t,time:t}));motion.switch.push(sample({switchStart:0,switchUntil:1,time:t}));}
   unit.godotMotion=motion;count++;
  }
 }
 writeUnit(dest,data);
}
console.log(JSON.stringify({bakedMotionModels:count,source:'ProjectWar_Old actorLocalPose',samplesPerAction:31}));