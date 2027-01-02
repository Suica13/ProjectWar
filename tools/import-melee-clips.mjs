// node tools/import-melee-clips.mjs <GundamWars_BattleOperation2_V5> [--check]
// Copy only the animation tracks. Weapon stats and unit loadouts belong to Project War.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';

const source = path.resolve(process.argv[2], 'Template/Unit/Animation/Cqb');
const library = path.resolve(import.meta.dirname, '../data/library');
const check = process.argv.includes('--check');
const bones = {
  arm19:'Head', arm20:'Eye', arm1:'Pelvis', arm2:'Body',
  arm3:'LeftArm', arm5:'LeftShoulder', arm4:'RightArm', arm6:'RightShoulder',
  arm10:'LeftWeapon', arm11:'RightWeapon', arm12:'Attachment12', arm13:'Attachment13',
  leg17:'LeftFoot', leg18:'LeftLeg', leg19:'RightFoot', leg20:'RightLeg'
};

function decode(block) {
  const scale = Number(block.match(/^KeyframeTimeScale:\s*([\d.]+)/im)?.[1]);
  assert(scale > 0, 'Missing KeyframeTimeScale');
  const curves = {};
  let duration = 0;
  for (const line of block.split(/\r?\n/)) {
    if (!/^(arm|leg)\d+_/i.test(line)) continue;
    const match = line.match(/^((?:arm|leg)\d+)_([\d.]+)s:\s*\{([^}]+)\}/);
    assert(match && bones[match[1]], line);
    const track = curves[bones[match[1]]] ??= {};
    const time = Number((Number(match[2])*scale).toFixed(6));
    duration = Math.max(duration, time);
    for (const field of match[3].split(',')) {
      const [channel,value] = field.split(':').map(x=>x.trim());
      assert(['x','y','dir'].includes(channel) && Number.isFinite(Number(value)), line);
      // The sub-arm variant overrides arm12 at the same times in the same block.
      (track[channel] ??= new Map()).set(time,Number(value));
    }
  }
  assert(duration > 0);
  for (const track of Object.values(curves))
    for (const [key,frames] of Object.entries(track)) track[key] = [...frames].sort((a,b)=>a[0]-b[0]);
  return {duration,curves};
}

// DH / DHL are offset by a quarter key between arms. Interpolate both
// tracks at their union of key times before subtracting the parent angle.
// Keep the source headings, but let the rig place each wrist and shoulder.
function dualSweep({duration,curves}) {
  function angle(track,t) {
    const i = track.findIndex(([time])=>time >= t);
    if (i < 0) return track.at(-1)[1];
    if (i === 0) return track[0][1];
    const [t0,a] = track[i-1], [t1,b] = track[i];
    return a + (b-a)*(t-t0)/(t1-t0);
  }
  function relative(child,parent) {
    const a = curves[child].dir, b = curves[parent].dir;
    const times = [...new Set([...a,...b].map(([t])=>t))].sort((x,y)=>x-y);
    return {dir:times.map(t=>[t,Number((angle(a,t)-angle(b,t)).toFixed(5)) || 0])};
  }
  const local = {Head:curves.Head,Body:curves.Body};
  for (const side of ['Left','Right']) {
    const arm = side+'Arm';
    local[arm] = relative(arm,'Body');
    local[side+'Shoulder'] = relative(side+'Shoulder',arm);
    local['Arm'+side[0]+'_WeaponRoot'] = relative(side+'Weapon',arm);
    local[side+'Leg'] = curves[side+'Leg'];
  }
  return {duration,space:'local',curves:local};
}

function put(file, data) {
  if (check) assert.deepEqual(JSON.parse(fs.readFileSync(file,'utf8')),data,file);
  else fs.writeFileSync(file,JSON.stringify(data,null,2).replace(/\[\s+([-\d.]+),\s+([-\d.]+)\s+\]/g,'[$1,$2]')+'\n');
}

const existing = new Set(['Common_Kick_A','Common_Kick_A_L','Common_Push_A','ZN_MA_08_Shock_A',
  ...'A A_L B B2 B3 B_L C Dash_A Double_A Double_B Double_F Double_G E F F_L G Thrust_A TwoHanded_A TwoHanded_A_L'.split(' ').map(k=>'Common_Melee_'+k)]);
const ids = {};
const seen = new Map();
const imported = [];
const files = fs.readdirSync(source,{recursive:true}).filter(f=>f.endsWith('.gw')).sort().sort((a,b)=>Number(a.startsWith('Combo'))-Number(b.startsWith('Combo')));
for (const file of files) {
  const name = path.basename(file,'.gw');
  const blocks = fs.readFileSync(path.join(source,file),'utf8').split(/^\[animation_/gm).slice(1);
  assert(blocks.length, file);
  for (const block of blocks) {
    // Some rig-specific files deliberately reuse a common section name.
    const id = blocks.length === 1 ? name : block.split(']')[0];
    assert(!ids[id],id);
    const clip = decode(block);
    const fingerprint = JSON.stringify(clip);
    const target = path.join(library,'animations',id+'.json');
    // Preserve hand-tuned clips. Repeated poses keep a searchable name but share the file.
    if (seen.has(fingerprint)) {
      ids[id] = seen.get(fingerprint);
      continue;
    }
    ids[id] = id;
    seen.set(fingerprint,id);
    if (existing.has(id)) {
      assert(fs.existsSync(target),target);
      continue;
    }
    // Rusted Warfare eases into the first key from rest. Godot's sampler
    // otherwise holds the first value all the way back to t=0.
    for (const bone of Object.values(clip.curves))
      for (const keys of Object.values(bone)) if (keys[0][0]>0) keys.unshift([0,0]);
    put(target, /^Common_Melee_Double_H(_L)?$/.test(id) ? dualSweep(clip) : clip);
    imported.push(id);
  }
}
put(path.join(library,'melee_clips.json'),ids);
console.log(Object.keys(ids).length,'bindings,',imported.length,check?'verified':'added');
