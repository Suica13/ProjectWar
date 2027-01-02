// Isolated library clips. Run from the repo root. Never change a loadout here.
// Times are 60 Hz source frames, trimmed to movement in Dash-Top / Dash-Front.
// frame, torso yaw, head yaw, axe/saber arm, wrist, free arm, lean, forward step,
// hip yaw, hand height. Yaw is unwrapped for the turning attack.
import fs from 'node:fs';
import {formatJson} from './unit-resources.mjs';
const clips={
  // The MOD holds a single pose while the chassis advances. Blend into
  // that stance and follow through without rotating the planted shoulder.
  Common_Melee_Thrust_A:[
    [0,0,0,0,0,0,0,0,0,0],
    [7,24,4,32,47,10,-2,-4,10,1],
    [11,19,2,27,29,4,-1,-3,8,2],
    [15,-22,-4,-15,16,-34,3,3,-15,0],
    [19,-31,-4,-18,16,-44,6,6,-21,0],
    [28,-31,-4,-18,16,-44,6,6,-21,0],
    [34,-16,-2,-10,12,-25,2,2,-10,0],
    [42,0,0,0,0,0,0,0,0,0]
  ],
  Common_Melee_Dash_A:[
    [0,0,0,0,0,0,0,0,0,0],
    [7,-13,-7,-38,-56,-26,-1,-3,-12,2],
    [11,-32,-8,-45,-37,-40,1,-3,-23,2],
    [15,-55,-9,-19,-11,-67,4,4,-36,1],
    [22,-60,-10,-6,23,-69,6,7,-42,0],
    [32,-56,-7,7,47,-66,6,5,-32,0],
    [36,-29,-3,44,76,-41,5,4,-6,0],
    [42,11,4,54,85,-10,2,3,10,0],
    [52,0,0,0,0,0,0,0,0,0]
  ],
  Common_Dash_Saber_Sweep:[
    // Keep the shield outside the left socket. Tuck it back on the wind-up
    // and let it follow the torso through the cut.
    [0,0,0,0,0,0,0,0,0,0],
    [2,-22,-6,-35,-46,-28,0.4,-1,-8,0.4],
    [4,-63,-15,-92,-103,-78,1.4,-4,-19,1.6],
    [6,-52,-6,-61,-85,-72,2.7,-3,-14,1.5],
    [8,-14,3,-13,-39,-40,3.9,1,8,1.0],
    [10,32,13,46,27,5,4.2,4,29,0.7],
    [12,63,23,86,82,37,3.8,6,36,0.4],
    [15,79,25,110,138,64,2.4,6,42,0],
    [18,76,19,107,145,64,1.7,5,39,0],
    [21,72,12,103,134,58,1.4,5,34,0],
    [24,37,4,58,76,25,0.8,3,17,0],
    [28,0,0,0,0,0,0,0,0,0]
  ],
  Common_Dash_Hawk_Sweep:[
    [0,0,0,0,0,0,0,0,0,0],
    [3,-26,-11,-54,-76,29,-0.4,-2,-9,0.6],
    [6,-78,-30,-119,-144,71,-1.1,-5,-35,1.6],
    [9,-90,-36,-122,-135,74,-0.8,-6,-45,2.8],
    [11,-84,-28,-106,-123,72,0.3,-5,-39,3.4],
    [13,-54,-10,-62,-84,56,2.4,-2,-17,2.7],
    [15,-10,1,-14,-27,20,4.0,1,6,1.7],
    [17,29,12,38,35,-22,4.2,4,20,0.9],
    [19,54,21,75,84,-48,3.9,5,28,0.1],
    [23,70,21,103,124,-58,3.0,6,35,-0.6],
    [28,68,14,100,121,-54,2.6,5,32,-0.5],
    [32,55,8,84,104,-44,1.7,4,24,0],
    [35,24,4,42,53,-21,0.8,2,13,0],
    [39,0,0,0,0,0,0,0,0,0]
  ],
  Common_Dash_Hawk_Spin:[
    [0,0,0,0,0,0,0,0,0,0],
    [4,19,7,33,48,-21,0.6,-2,9,1.0],
    [9,44,18,56,77,15,1,-5,32,1.4],
    [13,64,34,63,80,47,1.1,-5,60,1.8],
    [16,122,82,75,84,102,0.7,-2,120,2.2],
    [19,198,163,126,103,188,1.8,2,195,2.8],
    [21,257,232,206,170,246,2.6,5,243,2.6],
    [23,324,302,293,264,306,3.8,3,313,1.9],
    [25,368,348,366,339,342,4.2,1,350,1.2],
    [27,401,380,425,409,354,3.6,5,383,0],
    [30,425,386,466,482,329,2.5,6,395,-0.6],
    // The hit ends on frame 30. Bake enough distinct return poses for the
    // longest charged recovery, including a short follow-through at the wrist.
    [39,422,377,462,489,331,2,5,390,-0.5],
    [90,360,360,360,360,360,0,0,360,0]
  ]
};
// Keep the same spin and footwork. With a long saber and a forearm shield,
// pulling the wrist as far in as the compact axe crosses the opposite arm.
clips.Common_Dash_Saber_Spin=clips.Common_Dash_Hawk_Spin.map(key=>{
  const [frame,chest,head,arm,wrist,off,...rest]=key;
  return [frame,chest,head,Math.max(arm,chest-23),Math.max(wrist,chest-25),Math.max(off,chest-24),...rest];
});
const round=v=>Number(v.toFixed(6));
function turn(angle,x,y) {
  const r=angle*Math.PI/180;
  return [x*Math.cos(r)+y*Math.sin(r),y*Math.cos(r)-x*Math.sin(r)];
}
for(const [id,keys] of Object.entries(clips)){
  // Bake twice as many samples for the slower sweep. Do not stretch the charged spin.
  if(id.endsWith('_Sweep'))for(const key of keys)key[0]*=2;
  const curves={};
  for(let frame=0;frame<=keys.at(-1)[0];frame++){
    const i=keys.findIndex(k=>k[0]>=frame);
    const a=keys[Math.max(0,i-1)], b=keys[i];
    const t=i?(frame-a[0])/(b[0]-a[0]):0;
    const ease=t*t*(3-2*t);
    const u=id.endsWith('_Spin') && frame>30 ? ease : t*0.7+ease*0.3;
    const [,chest,head,arm,wrist,off,lean,step,hips,lift]=a.map((v,j)=>v+(b[j]-v)*u);
    function bone(name,x,y,dir,height=0) {
      const track=curves[name]??={x:[],y:[],dir:[],height:[]};
      for(const [k,v] of Object.entries({x,y,dir,height}))track[k].push([round(frame/60),round(v)]);
    }
    bone('Body',0,lean,chest);
    bone('Head',0,lean*1.22,head);
    bone('Eye',0,lean*1.22,head);
    bone('Pelvis',0,lean*0.22,hips);
    for(const side of [1,-1]){
      const prefix=side===1?'Right':'Left';
      const elbow=side===1?arm:off, blade=side===1?wrist:off;
      const [x,y]=turn(chest,9*side,0);
      const [hx,hy]=turn(elbow,side,11.55);
      const [gx,gy]=turn(blade,10*side,11.55);
      const h=side===1?lift:0;
      bone(prefix+'Arm',x-9*side,y+lean,elbow,h);
      bone(prefix+'Shoulder',x-9*side,y+lean,elbow,h);
      bone(prefix+'Weapon',x+hx-gx,y+lean+hy-gy,blade,h);
      const [lx,ly]=turn(hips,6*side+Math.abs(step)*side*0.23,0);
      const knee=Math.max(0,-side*step)*0.22;
      for(const part of ['Leg','Foot'])bone(prefix+part,lx-6*side,ly+lean*0.22+side*step,hips+side*Math.abs(step)*2,knee);
    }
  }
  for(const bone of Object.values(curves))for(const [key,values]of Object.entries(bone)){
    if(values.every(p=>p[1]===0))delete bone[key];
  }
  const file='data/library/animations/'+id+'.json';
  const contents=formatJson({duration:round(keys.at(-1)[0]/60),curves})+'\n';
  if(!fs.existsSync(file)||fs.readFileSync(file,'utf8')!==contents) fs.writeFileSync(file,contents);
}
