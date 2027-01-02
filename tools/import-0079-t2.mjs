// node tools/import-0079-t2.mjs <GW_BattleUniverse_DLC_0079> <ProjectGreed>
// Inputs are read-only. Authored overrides remain the designer's source of truth.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {readUnit, formatJson, packResources, runtimeData, cleanPropulsion, skillGrades} from './unit-resources.mjs';
import {importedCombatStats} from './unit-combat-stats.mjs';
import {importedHp} from './unit-durability.mjs';
import {bindT2Weapons} from './t2-weapon-bindings.mjs';
import {tuneChassis, kitTuning, priceSibling, inheritSystemStats} from './t2-unit-profiles.mjs';
import {configureStream} from './irradiation-profile.mjs';
import {applyWeaponFx} from './t2-weapon-fx.mjs';
import {tuneT2Weapons} from './t2-weapon-profiles.mjs';
import {installSpecialWeapons} from './special-weapons.mjs';

const [, , mod, greed] = process.argv;
assert(mod && greed, 'Specify both the MOD and Greed roots');
process.env.PROJECTWAR_MOD_ROOT = path.dirname(mod);
const require = createRequire(import.meta.url);
const economy = require(path.resolve(greed, 'shared/economy.js'));
const production = require(path.resolve(greed, 'shared/production-data.cjs'));
const text = file => fs.readFileSync(file, 'utf8').replaceAll('\r', '');
const read = file => JSON.parse(text(file));
const write = (file, value) => fs.writeFileSync(file, value + '\n');
const clone = structuredClone;
const assets = path.resolve(greed, 'assets');
const roles = read(path.join(greed, 'shared/unit-roles.json')).units;
const defs = read(path.join(assets, 'weapons.json')).definitions;
const catalog = read('data/catalog.json');
const menu = read('data/menu_reference.json');
const prices = read('data/production_prices.json');
const rig = read('data/library/skeletons/ProjectDuel_Humanoid.json');
const example = readUnit('data/authored/units/RGM_79.json').variants[0].unit;
const combos = new Map();
const library = new Map();
const updatedBindings = new Set();
for (const name of fs.readdirSync('data/library/weapons').sort()) {
  const file = 'data/library/weapons/' + name + '/weapon.json';
  if (!fs.existsSync(file)) continue;
  const w = readUnit(file);
  if (w.id && w.tuning) library.set(w.id, w);
  for (const swing of w.combos || []) if (!combos.has(swing.clip)) combos.set(swing.clip, swing);
}
const unitDir = id => path.join(assets, 'units', id);
const source = id => read(path.join(unitDir(id), 'unit.json'));

// G-Line backpack packages are fixed to the chassis. Only the carried gun
// varies. Preserve IDs already referenced by hangar formations.
function prepareGLine(u) {
  if (!['RX_81','RX_81ST','RX_81LA','RX_81FC','RX_81AS'].includes(u.id)) return;
  u.name = u.name.replace(/^GLine\s*/, '吉莱');
  if (u.localization?.zh) u.localization.zh.name = u.name;
  const original = u.weaponKits[0];
  function label(kit, zh, en, ja) {
    kit.name = zh;
    kit.localization = {zh:{name:zh},en:{name:en},ja:{name:ja}};
  }
  function gunKit(donorId, old, gun, id, cost) {
    const donor = source(donorId);
    const next = clone(original);
    next.id = id;
    next.cost = cost;
    next.weapons[next.weapons.indexOf(old)] = gun;
    assert(donor.weapons[gun] && original.weapons.includes(old));
    u.weapons[gun] = donor.weapons[gun];
    for (const layer of u.layers) {
      const ids = layer.visibleWhen?.kit;
      if (ids?.includes(original.id) && !ids.includes(id) && !layer.name.startsWith(old)) ids.push(id);
    }
    for (const layer of donor.layers.filter(l=>l.name===gun || l.name===gun+'_NotUsing')) {
      layer.visibleWhen.kit = [id];
      u.layers.push(layer);
      u.materials.textures[layer.texture] = path.resolve(unitDir(donorId),donor.materials.textures[layer.texture]);
    }
    return next;
  }
  if (u.id==='RX_81ST') {
    const late = gunKit('RGM_79C','EF_GLine_SBR','EF_HypeBazookaKai','kit_1',50);
    label(late,'后期火箭筒套件','Late Bazooka Kit','後期型バズーカ装備');
    u.weaponKits.push(late);
  } else if (u.id==='RX_81LA' || u.id==='RX_81FC') {
    const light = u.id==='RX_81LA';
    const rifle = gunKit('RX_81','EF_GLine_HBR','EF_GLine_SBR',light?'kit_0':original.id,0);
    label(rifle,'光束步枪套件','Beam Rifle Kit','ビーム・ライフル装備');
    u.weaponKits = [rifle];
    if (light) {
      label(original,'重光束步枪套件','Heavy Beam Rifle Kit','ヘビー・ビーム・ライフル装備');
      u.weaponKits.push(original);
    } else {
      delete u.weapons.EF_GLine_HBR;
      u.layers = u.layers.filter(l=>!l.name.startsWith('EF_GLine_HBR'));
      delete u.materials.textures['EF_GLine_HBR.png'];
    }
  } else if (u.id==='RX_81AS') {
    label(original,'霰弹枪套件','Shotgun Kit','ショットガン装備');
  }
}
const existing = new Set(['RX_78NT_1','MS_06FZ','RX_80PR_2']);
const ids = new Set();
for (const side of ['EFSF_0079', 'ZEON_0079']) {
  const dir = path.join(mod, 'Units/TechTree/Tech/Faction', side);
  const list = text(path.join(dir, 'TechList_' + side + '.ini'));
  for (const file of fs.readdirSync(path.join(dir, 'Common')).filter(f => /_T2_.*\.ini$/.test(f))) {
    const key = '[hiddenAction_' + file.split('.')[0];
    const section = list.split(key + '_Awake]')[1]?.split(key + '_NotByOther]')[0];
    assert(section, file);
    for (const [, id] of section.matchAll(/^Unlock_(\w+)/gm)) {
      if (!/^(Factory|Turret|Wall|Refinery|Institute|SupplyDepot|Academy|Beacon|HLV|Pilot)_|_OverLine/i.test(id)) ids.add(id);
    }
  }
}
const direct = ids.size;
for (const id of fs.readdirSync(path.join(assets,'units'))) {
  const file = path.join(unitDir(id),'unit.json');
  if (fs.existsSync(file) && !/_OverLine/i.test(id) && /0079_?T2/.test(text(file))) ids.add(id);
}
console.log('Tech unlocks', direct, 'with variants', ids.size);
const merge = (base, override) => {
  if (override === undefined) return clone(base);
  if (!override || Array.isArray(override) || typeof override !== 'object') return clone(override);
  const result = clone(base ?? {});
  for (const [key, value] of Object.entries(override)) result[key] = merge(result[key], value);
  return result;
};
function nativeWeapon(spec) {
  if (!spec.ref) return clone(spec);
  assert(defs[spec.ref], spec.ref);
  const result = merge(defs[spec.ref],spec.overrides);
  for (const key of spec.remove || []) delete result[key];
  return result;
}
// Keep the MOD's source identity. Different weapons can have the same title.
// A second barrel on an already merged weapon is a mount, not an inventory item.
const weaponAliases = new Map([
  ['ZN_TwinBeamSword_AF_A','ZN_TwinBeamSword_AF'], ['ZN_HeatSword_BF_B','ZN_HeatSword_BF'],
  ['Common_Cannon_NoStop','Common_Cannon'], ['Common_Cannon_NoStop_L','Common_Cannon_L']
]);
const weaponKey = key => {
  const id = key.replace(/_Lv2(?=_|$)/i,'');
  return weaponAliases.get(id) ?? id;
};
function kitWeaponKeys(u,kit) {
  const keys = new Map();
  for (const raw of kit.weapons) {
    const key = weaponKey(raw);
    if (['Common_Push_A','FullArmamentSalvo'].includes(key) || key.endsWith('_Sniper_Aim')) continue;
    const native = nativeWeapon(u.weapons[raw]);
    const parent = native.availability?.mergedInto ||
      (key==='ZN_MS_06V_Cannon_Fake' ? 'ZN_MS_06V_Cannon' : null);
    if (parent && kit.weapons.includes(parent)) continue;
    if (!keys.has(key) || key===raw) keys.set(key,raw);
  }
  return [...keys.values()];
}
const seenAssets = new Map();
// Only the image data is shared. Texture keys, paint groups, layer names
// and bone bindings remain local to each unit. LED overrides are path based.
const art = new Map();
const masks = read('data/presentation/led_overrides.json');
// Previously imported UI and projectile assets also appear on WIP forms.
const baseline = new Set(['res://assets/shared/equipment/Boost_1.png','res://assets/ui/technology/RX_80PR_2.png']);
function indexArt(file) {
  for (const [url] of text(file).matchAll(/res:\/\/assets\/(?:units|shared\/equipment|weapons|effects|projectiles)\/[^"]+?\.png/g)) baseline.add(url);
}
for (const entry of catalog.units) {
  if (ids.has(entry.id) && !existing.has(entry.id)) continue;
  const file = entry.file?.replace(/^res:\/\//,'');
  if (!file || !fs.existsSync(file)) continue;
  indexArt(file);
}
for (const [id,w] of library) {
  const file = 'data/library/weapons/'+id+'/weapon.json';
  if (w.importGroup!=='0079T2' && fs.existsSync(file)) indexArt(file);
}
for (const folder of fs.readdirSync('data/library/weapons')) {
  const visuals = 'data/library/weapons/'+folder+'/visuals';
  if (!fs.existsSync(visuals)) continue;
  for (const file of fs.readdirSync(visuals)) if (file.endsWith('.json')) indexArt(visuals+'/'+file);
}
for (const name of ['HADES','HADES_2']) indexArt('data/library/abilities/'+name+'.json');
for (const name of ['System_Red_Top','System_Red_Bot']) indexArt('data/library/effects/'+name+'.json');
for (const url of [...baseline].sort()) {
  if (url in masks || !fs.existsSync(url.slice(6))) continue;
  const signature = fs.readFileSync(url.slice(6)).toString('base64');
  if (!art.has(signature)) art.set(signature,url);
}
function install(file, folder, owner) {
  const basename = path.basename(file);
  const dest = 'assets/' + folder + '/';
  fs.mkdirSync(dest,{recursive:true});
  let out = dest + basename;
  const bytes = fs.readFileSync(file);
  if (basename.endsWith('.png')) {
    // Do not overwrite the artist's replacement or re-import the older blade.
    // Long and XL emitter sheets have different anchors and keep their own art.
    if (['EF_BeamSaber.png','GBO2_EF_BeamSaber.png','Common_ArmBeamSaber.png'].includes(basename) &&
        bytes.readUInt32BE(16)===100 && bytes.readUInt32BE(20)===70)
      return 'res://assets/shared/equipment/'+basename.replace(/^GBO2_/,'');
    const signature = bytes.toString('base64');
    if (!('res://'+out in masks) && art.has(signature)) return art.get(signature);
    if (fs.existsSync(out) && !bytes.equals(fs.readFileSync(out))) out = dest + owner + '_' + basename;
    // Heads with a closed frame use the difference mask. Single-frame
    // variants of the same sheet use its shared manual lens coordinates.
    art.set(signature,'res://'+out);
  }
  if (fs.existsSync(out) && !bytes.equals(fs.readFileSync(out))) out = dest + owner + '_' + basename;
  if (!fs.existsSync(out)) fs.writeFileSync(out,bytes,{flag:'wx'});
  else assert(bytes.equals(fs.readFileSync(out)), 'Asset conflict: ' + out);
  return 'res://' + out;
}
function media(value, id) {
  if (Array.isArray(value)) return value.map(v => media(v,id));
  if (value && typeof value === 'object') return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,media(v,id)]));
  if (typeof value !== 'string' || !value.startsWith('../')) return value;
  const file = path.resolve(unitDir(id),value);
  if (!seenAssets.has(file)) seenAssets.set(file, install(file,path.basename(path.dirname(file)),id));
  return seenAssets.get(file);
}
function structure(u) {
  const bones = u.skeleton;
  const out = {};
  // The MOD has model-space hand tracks, but no intermediate Duel sockets.
  // Add the sockets in bind space before converting their children to locals.
  if (u.unitTags.includes('MS') && ['LeftArm','RightArm','Body','Pelvis','LeftLeg','RightLeg'].every(k=>bones[k])) {
    for (const [key,mount] of Object.entries(rig)) {
      const arm = bones[mount.parent];
      if (!key.endsWith('_WeaponRoot') || bones[key] || !arm) continue;
      // The Gelgoog and GP02 fists sit farther out on their 32 px arm sheets.
      const wide = key==='ArmR_WeaponRoot' && u.layers.some(l=>l.bone==='RightWeapon' &&
        /^(ZN_TwinBeamSword|EF_BeamSaber_Green)/.test(l.texture));
      const {x,y} = wide ? {x:5.75,y:13.25} : mount;
      const a = (arm.endDirOffset||0)*Math.PI/180;
      bones[key]={x:arm.x+x*Math.cos(a)+y*Math.sin(a),
        y:arm.y+y*Math.cos(a)-x*Math.sin(a),endDirOffset:arm.endDirOffset||0};
    }
  }
  for (const [key,bone] of Object.entries(bones)) {
    const parent = rig[key]?.parent || '';
    const p = bones[parent];
    if (!p) { out[key] = {...bone,parent:''}; continue; }
    const a = (p.endDirOffset || 0)*Math.PI/180;
    const dx = bone.x - p.x, dy = bone.y - p.y;
    out[key] = {...bone,parent,x:dx*Math.cos(a)-dy*Math.sin(a),y:dy*Math.cos(a)+dx*Math.sin(a)};
    if (p.endDirOffset) out[key].endDirOffset = (bone.endDirOffset||0)-p.endDirOffset;
  }
  u.skeleton = out;
  u.rig = {version:2,space:'parent-local',animationSpace:'legacy-model'};
}
const stats = {kits:0, weapons:new Set(), ships:0, batteries:new Set(), missingPrice:[], empty:[]};
const round = value => Math.round(value*10000)/10000;
// The upstream timeline interleaves all mounts. Only retain the first physical
// turret's pattern, preserving simultaneous barrels and intra-burst delays.
function battery(w, native, unit) {
  const t = native.nativeTiming;
  const fixed = w.id==='EF_BigTrayClass_MainCannon';
  if (t?.entry !== 'automatic_turret' && !w.id.startsWith('Common_Turret_Mortar_') && !fixed) return;
  const offsets = [];
  let time = 0;
  for (const step of native.attack.steps) {
    time += step.delay || 0;
    if (step.shots && (step.moduleId ? step.moduleId===native.moduleIds[0] : step.muzzleIndex===0))
      for (let i=0;i<step.shots;i++) offsets.push(round(time));
  }
  // Greed compresses repeated AA sequences in the action preview. The native
  // timing includes all shots even for fixtures which only display half.
  const count = t.firingEvents / (native.moduleIds?.length || native.muzzle.mounts.length);
  if (t.entry==='automatic_turret') {
    const root = path.join(path.dirname(mod),unit.source.split('/')[0]);
    let ini = text(path.join(root,t.source));
    // The green Magellan, for example, inherits the normal turret's timers.
    const parent = ini.match(/ROOT:(Units\/BattleUnits\/[^\r\n,"]+_Turret_[^\r\n,"]+\.ini)/);
    if (parent) ini += '\n' + text(path.join(root,parent[1]));
    const cd = Number(ini.match(/@global\s+\w+_CD\s*=\s*([\d.]+)/)?.[1]);
    const rounds = Number(ini.match(/@global\s+\w+_Shoot\s*=\s*([\d.]+)/)?.[1]);
    assert(cd===t.cooldown && count % rounds === 0, 'Check MOD timing '+w.id);
  }
  if (offsets.length < count && offsets.length > 1 && offsets[1]>0)
    while (offsets.length < count) offsets.push(round(offsets.length*t.duration/(count-1)));
  assert(offsets.length===count && t.cooldown>0 && w.muzzle.mounts.length, w.id);
  w.turretTiming = {offsets, cooldown:t.cooldown};
  if (fixed) w.turretTiming.fixedMounts = true;
  w.tuning.interval = t.cooldown;
  w.tuning.windup = 0;
  w.fireMode = 'auto';
  for (const key of ['fireCycle','volley','burst','simultaneousMounts']) delete w[key];
  stats.batteries.add(w.id);
}

const templates = {
  beam_rifle:'EF_GroundTypeBeamRifle', beam_spray:'EF_BeamSprayGun', beam_gun:'EF_BeamGun',
  beam_cannon:'EF_RX_77_4_BeamCannon', beam_shotgun:'ZN_ApsarasIII_ChestBeam',
  shell_shotgun:'ZN_Shotgun', machine_gun:'EF_90mmMG', cannon:'Common_Cannon',
  grenade:'Common_Grenade_A', grenade_launcher:'Common_ArmGL', mortar:'Common_Mortar',
  bazooka:'EF_HypeBazooka', missile:'Common_DoubleMS_DEPP_ROG', melee:'EF_BeamSaber_AF_A',
  nuke:'ZN_MS_06C_Bombing_Nuke', sniper:'EF_LongRangeBeamSniperRifle'
};
function newWeapon(id,native,owner,ship) {
  let template = templates[native.category];
  if (native.type==='beam' && native.category==='bazooka') template='ZN_BeamBazooka';
  if (native.type==='shell' && native.category==='sniper') template='ZN_135mmAntiShipSniper';
  if (native.type==='beam' && native.category==='cannon') template='EF_RX_77_4_BeamCannon';
  if (!template) template = native.type==='beam'?'EF_BeamGun':/MS|Missile/.test(id)?templates.missile:'Common_ArmGL';
  const base = library.get(template);
  assert(base,template);
  const w = {id, level:1, importGroup:'0079T2', icon:base.icon,template:base.template, tuning:clone(base.tuning)};
  for (const key of ['name','type','slot','clip','category','localization','moduleIds','nativePayload',
    'damageComponents','damagePerShot','targetModifiers','partBreakModifier','hitEffect','muzzleEffects','sound',
    'projectile','chargeMuzzle','requiredParts','muzzle']) {
    if (native[key] != null) w[key] = media(native[key],owner);
  }
  w.damage = w.damagePerShot || 0;
  const steps = native.attack?.steps || [];
  const t = native.nativeTiming || {};
  const shots = steps.filter(s=>s.shots);
  w.displayIndex = steps.find(s=>s.weaponDisplayIndex!=null)?.weaponDisplayIndex ?? native.displayIndex ?? base.displayIndex ?? 0;
  if (native.type==='melee') {
    w.combos = [];
    let swing, stage;
    for (const step of steps) {
      if (step.animation) {swing = step.animation;stage = undefined;}
      if (!step.shots) continue;
      // Multi-hit swings share one animation, even when the MOD schedules
      // separate hit events for the two hands.
      if(stage) {
        stage.strikes+=Number(step.shots);
        continue;
      }
      const clip = swing || w.clip || 'Common_Melee_A';
      const c = clone(combos.get(clip) || base.combos[0]);
      stage=c;
      c.strikes=Number(step.shots);
      c.clip = clip;
      c.displayIndex = w.displayIndex;
      c.swingEffects = step.swingEffects || [];
      c.cqbDamage = w.nativePayload?.CqbDamage ?? w.damage;
      c.dpDamage = w.nativePayload?.DpDamage ?? c.dpDamage;
      w.combos.push(c);
    }
    if (!w.combos.length) w.combos = [clone(base.combos[0])];
    w.clip = w.combos[0].clip;
    w.tuning.interval = t.cooldown || w.tuning.interval;
    return w;
  }
  if (ship) {
    w.infiniteAmmo = true;
    w.energyMode = 'free';
    const speed = Math.max(100,(w.projectile?.speed || 45)*20);
    const range = native.category === 'machine_gun' ? 1350 : native.category === 'missile' ? 2800 : 4500;
    w.tuning = {magazine:0,reload:0,windup:0,switchTime:0.1,interval:t.cooldown||1,speed,range,lifetime:range/speed};
    return w;
  }
  for (const key of ['parameters','heat','fireMode','reserve','mortar','locksActions','guidance','trackingTime'])
    if (base[key]!=null) w[key]=clone(base[key]);
  if (native.category==='missile' && w.projectile) {
    w.lockSeconds = base.lockSeconds || 1;
    w.projectile.homingTurnRate ??= base.projectile.homingTurnRate;
  }
  if (w.mortar) return w;
  if (native.category!=='machine_gun') {
    w.tuning.interval = t.cooldown || w.tuning.interval;
    w.tuning.windup = round(t.firstShot || 0);
    const times = [];
    let time = 0;
    for (const step of steps) {
      time += step.delay || 0;
      if (step.shots) times.push(round(time));
    }
    if (times.length > 1) {
      w.volley = {count:times.length,interval:round(times[1]-times[0]),schedule:times.map(time=>({time:round(time-times[0])}))};
      if (w.heat) w.heat.perShot /= times.length;
      if (w.tuning.magazine) w.tuning.magazine = Math.max(w.tuning.magazine,times.length);
    }
  }
  return w;
}
function weapon(u,raw,ship) {
  const key = weaponKey(raw);
  const spec = u.weapons[raw];
  const first = spec.ref?.replace(/__lv2$/, '__lv1');
  const native = nativeWeapon(first && defs[first] ? {...spec,ref:first} : spec);
  const existing = library.get(key)?.importGroup === '0079T2' ? null : library.get(key);
  const w = existing ? clone(existing) : newWeapon(key,native,u.id,ship);
  delete w.unitMount;
  if (native.requiredParts) w.requiredParts = native.requiredParts;
  if (native.muzzle && !(existing?.muzzle && w.parameters?.kind==='head_vulcan')) w.muzzle = native.muzzle;
  if (ship) battery(w,native,u);
  if (u.weapons[raw+'_Sniper_Aim'] && w.projectile) {
    const scope = library.get(w.type==='beam'?'EF_LongRangeBeamSniperRifle':'ZN_135mmAntiShipSniper');
    w.category = 'sniper';
    w.scopeExtraPercent ??= scope.scopeExtraPercent;
    w.projectile.spreadAngle ??= scope.projectile.spreadAngle;
    w.projectile.scopedSpreadAngle ??= scope.projectile.scopedSpreadAngle;
  }
  if (key==='Common_MortarDouble' && w.muzzle?.mounts?.length) delete w.disabled;
  if (native.clip && (native.clip in u.animations)) w.clip = native.clip;
  const display = native.attack?.steps?.find(s=>s.weaponDisplayIndex!=null)?.weaponDisplayIndex;
  if (display != null) w.displayIndex = display;
  const phases = [];
  let pose = display;
  for (const step of native.attack?.steps||[]) {
    if (step.weaponDisplayIndex!=null) pose=step.weaponDisplayIndex;
    if (step.shots) phases.push(pose);
  }
  for (const [index,swing] of (w.combos || []).entries()) {
    if (swing.clip) swing.clip = swing.clip.split('__Armory_')[0];
    if (phases[index]!=null) swing.displayIndex = phases[index];
  }
  if (u.id==='RGC_80' && (key==='Common_Cannon'||key==='Common_Mortar')) {
    const mount = {clipAtMuzzle:true,muzzle:{layer:'RGC_80_Cannon',point:{x:0,y:-17.5}},clip:'Common_Cannon_Shoot_A'};
    u.weaponMounts = {shoulder_cannon_right:mount};
    w.muzzle = mount.muzzle;
    if (key==='Common_Cannon') w.unitMount = 'shoulder_cannon_right';
  }
  for (const mount of w.muzzle?.mounts || [w.muzzle]) {
    if (!mount?.layer) continue;
    for (const layer of u.layers) {
      if (layer.name!==mount.layer) continue;
      const cond = layer.visibleWhen ||= {};
      if (/Arm|Hand|Weapon/.test(layer.bone) && (typeof cond.weaponDisplayIndex==='number' || layer.name==='EF_90mmMG_L')) {
        if (typeof cond.weaponDisplayIndex==='number') w.readyDisplayIndex = w.displayIndex = cond.weaponDisplayIndex;
        cond.heldWeapon = [...new Set([...[cond.heldWeapon||[]].flat(),key])];
        const stored = u.layers.find(l=>l.name===layer.name+'_NotUsing');
        if (stored) {
          stored.visibleWhen ||= {};
          stored.visibleWhen.heldWeapon = {not:cond.heldWeapon};
          delete stored.visibleWhen.weaponDisplayIndex;
        }
      }
    }
  }
  stats.weapons.add(key);
  return w;
}
function irradiation(s,id) {
  const w = clone(library.get('EF_RX_77_4_BeamCannon'));
  for (const key of ['unitMount','heat','parameters','simultaneousMounts','volley','burst']) delete w[key];
  const count = Math.max(1,Math.round(s.fireSeconds*10));
  return {...w,id:s.sourceWeapon,importGroup:'0079T2',name:s.name,localization:s.localization||{},clip:null,chargeSeconds:s.chargeSeconds,
    damage:s.damageComponents.beam, damagePerShot:s.damageComponents.beam, damageComponents:s.damageComponents,
    muzzle:s.muzzle,chargeMuzzle:s.chargeMuzzle,beamColor:s.visualColor,sound:media(s.fireSound,id),fireMode:'charge',infiniteAmmo:true,
    tuning:{...w.tuning,windup:0,interval:s.fireSeconds+5,range:Math.round(s.beamLength*2.6)},
    volley:{count,interval:0.1},requiredParts:s.requiredParts||[]};
}
// Both blades use display index 1. Only the rifle kit draws the high-output saber.
function equipG3Melee(unit, weapons, index) {
  const bazooka = weapons.some(w=>w.id==='EF_HypeBazooka_Double');
  const id = bazooka ? 'EF_BeamJavelin_BF_B' : 'EF_BeamSaber_AF_Charge';
  assert(weapons[index]?.type==='melee' && library.has(id), 'Invalid G3 first weapon');
  weapons[index] = clone(library.get(id));
  if (bazooka) unit.layers = unit.layers.filter(l=>l.name!=='EF_BeamSaber_AF_Fast');
  const blade = unit.layers.find(l=>l.name===(bazooka?'EF_BeamJavelin_BF':'EF_BeamSaber_AF_Fast'));
  delete blade.hidden;
  blade.equipmentOwners = [id];
  blade.visibleWhen.heldWeapon = blade.equipmentOwners;
}
function variant(base,kit,ship) {
  const u = clone(base);
  const keys = kitWeaponKeys(u,kit);
  const weapons = keys.map(key=>weapon(u,key,ship));
  const blades = weapons.filter(w=>w.type==='melee' && (w.damageComponents?.meleeBeam || w.damageComponents?.beam));
  const pairs = blades.filter(w=>w.id.includes('BeamSaber_Double'));
  for (const w of pairs) {
    // The RX-81 light armour shares a weapon definition with the White Dingo GM,
    // but its two physical saber mounts use pose 11 rather than pose 1.
    const pair = u.layers.filter(l=>l.name.startsWith(w.id) && !l.hidden);
    const index = pair[0]?.visibleWhen?.weaponDisplayIndex;
    if (typeof index==='number' && pair.length===2 && pair[1].visibleWhen?.weaponDisplayIndex===index) {
      w.readyDisplayIndex = w.displayIndex = index;
      for (const swing of w.combos) swing.displayIndex = index;
    }
  }
  for (const layer of u.layers) {
    if (pairs.length && /^Body_BeamSaber[LR]/.test(layer.name)) {
      const when = layer.visibleWhen ||= {};
      when.heldWeapon = {not:pairs.map(w=>w.id)};
    }
    if (!/Arm|Weapon/.test(layer.bone) || /NotUsing|^Body_/.test(layer.name)) continue;
    if (!/Beam(Saber|Sword|Lance|Dagger|Pickaxe|Javelin)|YMS_15E_Lance_1/.test(layer.texture)) continue;
    if (layer.hidden) continue;
    const index = layer.visibleWhen?.weaponDisplayIndex;
    const owners = blades.filter(w=>w.id.includes('Javelin')===layer.texture.includes('Javelin') &&
      w.id.includes('BeamSaber_Double')===layer.name.includes('BeamSaber_Double') &&
      (index==null || [w.displayIndex,...w.combos.map(c=>c.displayIndex)].some(value=>[index].flat().includes(value))));
    if (!owners.length) { layer.hidden = true; continue; }
    // These sheets pivot at their centre, 13.5 px above the actual grip.
    // Anchor the handle to the palm through the whole strike, even when the
    // generic weapon track turns faster than the forearm.
    if (layer.bone==='RightWeapon' && u.skeleton.ArmR_WeaponRoot &&
        /^(ZN_TwinBeamSword|EF_BeamSaber_Green)/.test(layer.texture)) {
      const theta = (layer.rotation||0)*Math.PI/180;
      const grip = 13.5*(layer.scale||1)*(layer.scaleY||1);
      layer.bone = 'ArmR_WeaponRoot';
      layer.offset = {x:round(grip*Math.sin(theta)), y:round(grip*Math.cos(theta))};
    }
    layer.equipmentOwners = owners.map(w=>w.id);
    layer.visibleWhen ||= {};
    layer.visibleWhen.heldWeapon = layer.equipmentOwners;
  }
  for (const s of u.skills) if (s.type==='irradiation') weapons.push(irradiation(s,u.id));
  if (!ship) {
    bindT2Weapons(u, weapons, kit.id, library, mod);
    tuneT2Weapons(weapons, library);
    // The RTS used one trigger for both Jäger firing modes. They share a
    // physical muzzle here but must have separate main slots and heat pools.
    const mg = 'ZN_MS_14JG_BMG';
    const sniper = mg+'_Sniper';
    if (weapons.some(w=>w.id===mg) && !weapons.some(w=>w.id===sniper)) weapons.push(clone(library.get(sniper)));
    for (const [i,w] of weapons.entries()) {
      let id = w.id;
      if (u.id==='RGM_79SC' && id==='Common_ArmBeamSaber_B') id='Common_ArmBeamSaber_AF';
      if (u.id==='MS_14A' && kit.id==='beam_rifle' && id==='ZN_TwinBeamSword_A') id='ZN_TwinBeamSword_AF';
      if (['Common_ArmBeamSaber_AF','ZN_TwinBeamSword_AF',mg,sniper,'EF_HypeBazooka_Double'].includes(id)) {
        weapons[i]=clone(library.get(id));
      }
      // Tuning rebuilds the salvo schedule. Keep paired rounds tied to the
      // actual hand layers when regenerating a kit from the source mod.
      const preset = library.get(id);
      if (preset?.volley?.fixedBarrels && weapons[i].volley) {
        const paired = weapons[i];
        paired.volley.fixedBarrels = true;
        paired.anyParts = clone(preset.anyParts);
        paired.requiredParts = clone(preset.requiredParts);
        for (const mount of paired.muzzle.mounts) {
          const layer = u.layers.find(l => l.name === mount.layer);
          if (layer?.bone === 'LeftArm') layer.requiredParts = ['leftArm'];
          if (layer?.bone === 'RightArm') layer.requiredParts = ['rightArm'];
        }
      }
    }
    for (const layer of u.layers) {
      const when=layer.visibleWhen;
      if (layer.name==='Common_ArmBeamSaber_B' && u.id==='RGM_79SC') {
        layer.name='Common_ArmBeamSaber_AF';
        layer.offset.y=17;
        when.heldWeapon=layer.equipmentOwners=[layer.name];
      } else if (layer.name==='ZN_TwinBeamSword_A' && ['MS_14A','MS_14C'].includes(u.id)) {
        when.heldWeapon=layer.equipmentOwners=['ZN_TwinBeamSword_A','ZN_TwinBeamSword_AF'];
      } else if ([mg,mg+'_NotUsing'].includes(layer.name)) {
        layer.equipmentOwners=[mg,sniper];
        when.heldWeapon=layer.name===mg ? layer.equipmentOwners : {not:layer.equipmentOwners};
      } else {
        if (Array.isArray(when?.heldWeapon)) when.heldWeapon=when.heldWeapon.map(weaponKey);
        if (layer.equipmentOwners) layer.equipmentOwners=layer.equipmentOwners.map(weaponKey);
      }
    }
    for (const w of weapons) {
      applyWeaponFx(w);
      if (w.irradiation && !w.irradiation.short) configureStream(w,mod);
      if (u.id==='RX_81ST' && w.id==='EF_HypeBazookaKai') {
        w.name='后期火箭筒';
        w.localization={zh:{name:w.name},en:{name:'Late Bazooka'},ja:{name:'後期型バズーカ'}};
      }
      stats.weapons.add(w.id);
      // packResources normally stores changes only on the unit. Also refresh
      // the generated preset once so the editor gets the same initial binding.
      // Hand-authored weapons and per-unit differences remain untouched.
      if (updatedBindings.has(w.id) || w.importGroup!=='0079T2') continue;
      updatedBindings.add(w.id);
      const file = 'data/library/weapons/'+w.id+'/weapon.json';
      write(file,formatJson(packResources(runtimeData(JSON.parse(JSON.stringify(w))))));
    }
  }
  if (ship) weapons.forEach(applyWeaponFx);
  // The Bst trial is a per-kit override. Keep the common Pale Rider preset.
  if (u.id==='RX_78_5_Bst') {
    for (const w of weapons) if (w.id==='EF_Minigun') {
      w.visualFx={...w.visualFx,shot:'rotary',fire:'rotary'};
      // The source plays a separate action, leaving shoot_sound_vol at zero.
      w.sound={file:'res://assets/sounds/BstGatling.ogg',volume:0.32};
    }
  }
  for (const gun of weapons) if (gun.clip && !u.animations[gun.clip]) gun.clip = null;
  u.skills=[];
  const main_slots=[],secondary_slots=[];
  for (const [i,w] of weapons.entries()) {
    if (['RX_81ST','RX_81LA','RX_81FC','RX_81AS'].includes(u.id) &&
        ['EF_RX_81_GG','EF_RX_81_MS','EF_RGC_83_DoubleBeamCannon','Common_Cannon'].includes(w.id)) {
      w.slot = "secondary";
      secondary_slots.unshift(i);
      continue;
    }
    const sub = w.type!=='melee' && !w.mortar && (ship ? /_(AA|MG|AMS)(_\d+)?$/.test(w.id) :
      /^Common_(DoubleVulcan|ArmMG|ArmBR|ArmGL|ArmGrenadeLauncher|Cannon|DoubleCannon)/.test(w.id) ||
      /^(EF_HFA_78_3_BodyMS|ZN_MA_06_MS|EF_RX_78GP02A_MRLS_S|EF_GP_03D_MSL_AMS)$/.test(w.id) ||
      ['secondary','fixed'].includes(u.weapons[keys[i]] && nativeWeapon(u.weapons[keys[i]]).slot) && !w.muzzle?.layer);
    (sub?secondary_slots:main_slots).push(i);
  }
  // Deployment selects the second main slot. Keep extra melee attacks and
  // consumables behind the actual gun, including the Striker's three melee options.
  const melee = main_slots.findIndex(i=>weapons[i].type==='melee');
  if (melee>0) main_slots.unshift(...main_slots.splice(melee,1));
  if (!main_slots.some(i=>weapons[i].type!=='melee') && secondary_slots.length) main_slots.push(secondary_slots.shift());
  if (melee>=0 && main_slots.length>2) {
    const gun=main_slots.findIndex(i=>{
      const w=weapons[i];
      return w.type!=='melee' && !w.mortar && !/Panzerfaust|Grenade|EyeFlash|Leader|_GL$|^EF_Railgun_79_D_MS$/.test(w.id);
    });
    if (gun>1) main_slots.splice(1,0,...main_slots.splice(gun,1));
  }
  if (!weapons.length) {
    stats.empty.push(u.id+'/'+kit.id);
    weapons.push(clone(library.get('none')));
    main_slots.push(0);
  }
  const tuning = kitTuning(u,kit,weapons);
  if (u.id==='RX_78_3') {
    equipG3Melee(u,weapons,main_slots[0]);
    assert(weapons[main_slots[2]]?.id==='EF_BeamSaber_Double_AALDF','Missing G3 dual sabers');
    [main_slots[0],main_slots[2]] = [main_slots[2],main_slots[0]];
  }
  delete u.weapons;
  delete u.animations;
  return {id:kit.id,name:kit.name,localization:kit.localization||{},...tuning,
    unit:u,weapons,skills:[],main_slots,secondary_slots};
}

function convert(id) {
  const u = source(id);
  const fixedArmor = id==='RGM_79FP' || id==='FA_78_1';
  if (fixedArmor) {
    if (u.sourceStats?.nativeSkills) u.sourceStats.nativeSkills=u.sourceStats.nativeSkills.filter(skill=>skill!=='ExitUnit');
    u.mechanics=u.mechanics?.filter(entry=>entry.id!=='ExitUnit');
  }
  prepareGLine(u);
  cleanPropulsion(u);
  const ship = u.unitTags.includes('Ship');
  const aircraft = !ship && u.unitTags.includes('Aircraft');
  if (ship) stats.ships++;
  const vehicle = ship?'ship':aircraft?'aircraft':'mech';
  const animations = {};
  for (const [key,file] of Object.entries(u.animations)) animations[key]=read(path.resolve(unitDir(id),file));
  if (id==='RGM_79SC') {
    const donor=readUnit('data/units/RGM_79G.json').animations;
    for (const key of ['Common_Melee_A','Common_Melee_F']) animations[key]=donor[key];
  }
  if (id==='MS_14A') animations.Common_Melee_F=read('data/library/animations/Common_Melee_F.json');
  if (id==='RX_78_3') {
    const clip=library.get('EF_BeamSaber_AF_Charge').clip;
    animations[clip]=read('data/library/animations/'+clip+'.json');
  }
  const equipment = new Set(u.layers.filter(l=>l.visibleWhen?.weaponDisplayIndex!=null ||
    /weapon|cannon|turret|gun|rifle|shield|bazooka|missile|vulcan|gatling|saber|axe/i.test(l.name)).map(l=>l.texture));
  for (const [key,file] of Object.entries(u.materials.textures)) {
    const folder = equipment.has(key)?'shared/equipment':'units/'+id+'/textures';
    u.materials.textures[key]=install(path.resolve(unitDir(id),file),folder,id);
  }
  // A copied turret, shield or hand weapon may already be part of an older
  // unit's body atlas. Its directory no longer describes its role here.
  for (const layer of u.layers) {
    const url = u.materials.textures[layer.texture];
    if (!url) continue;
    if (equipment.has(layer.texture) === url.startsWith('res://assets/units/'))
      layer.paintScope = equipment.has(layer.texture) ? 'weapon' : 'unit';
  }
  u.materials.icon = u.materials.textures[u.materials.icon];
  // Some MS have just one head sprite. Keep the housing when unpiloted,
  // and hide only its LED using the normal visor state.
  if (id==='MSM_04N') u.layers=u.layers.filter(l=>l.name!=='Head_Close');
  if (!u.layers.some(l=>l.name==='Head_Close')) {
    const head = u.layers.find(l=>l.name==='Head');
    if (head?.visibleWhen) delete head.visibleWhen.visorClosed;
  }
  u.tags = u.tags.map(t=>t==='UC_0079_T2'?'0079T2':t);
  // A T1 rebuild can replace the catalog before T2 runs. Keep the unit's release flag.
  const file = 'data/units/' + id + '.json';
  const previous = fs.existsSync(file) ? read(file).variants[0].unit : undefined;
  u.wip = previous?.wip ?? (id!=='RGC_80');
  u.combatRole = roles[id]?.role || 'normal';
  u.stats.hp = importedHp(u);
  u.stats.cost = id==='RGC_80'?400:Math.max(25,Math.round(u.stats.cost/25)*25);
  if (ship || aircraft) u.vehicleController = {type:vehicle,turrets:u.stats.visualTurrets||u.stats.modules||[],flightHeight:aircraft?30:0,inertia:ship?1.2:0.25};
  delete u.stats.modules;
  delete u.stats.visualTurrets;
  u.duel = clone(example.duel);
  u.mobility = clone(example.mobility);
  delete u.mobility.units;
  Object.assign(u,importedCombatStats(u,{rawMod:true}));
  if (u.unitTags.includes('MS')) u.godotMotion = clone(example.godotMotion);
  structure(u);
  const abilities = new Set();
  if (Object.keys(u.weapons).includes('Common_Push_A')) abilities.add('tackle');
  if (u.unitTags.includes('Hover')) abilities.add('hover_movement');
  for (const s of u.skills||[]) if (['Common_FullBoost','Common_OverBoost','HADES'].includes(s.id)) abilities.add(s.id);
  tuneChassis(u,abilities,vehicle);
  u.abilities = [...abilities].map(key=>readUnit('data/library/abilities/'+key+'.json'));
  // MOD conversions are actions, not skills. Preserve the linked Project War
  // chassis, kit map and weapon aliases through a subsequent T2 rebuild.
  const linked = previous?.abilities?.filter(a=>['armor_purge','ejection'].some(id=>a.id===id||a.$resource==='res://data/library/abilities/'+id+'.json'));
  if (linked?.length && !fixedArmor) u.abilities.unshift(...linked);
  for (const ability of u.abilities) {
    if (ability.id==='tackle') {
      ability.level=Math.max(1,Math.min(3,u.tackleGrade||1));
      ability.description=skillGrades.tackle[ability.level-1];
    }
    if (ability.id!=='HADES') continue;
    const target = u.skills.find(s=>s.id==='HADES').formUnitId;
    const system = source(target);
    const layers=[],textures={};
    for (const part of system.layers) {
      const normal=u.layers.find(l=>l.name===part.name);
      if (!normal || normal.texture===part.texture) continue;
      layers.push({name:part.name,texture:part.texture});
      textures[part.texture]=install(path.resolve(unitDir(target),system.materials.textures[part.texture]),'units/'+target+'/textures',target);
    }
    ability.form = {layers,textures};
  }
  u.tackleSkillConfigured = abilities.has('tackle');
  u.skills = (u.skills||[]).filter(s=>s.ref?.includes('__skill_irradiation')).map(nativeWeapon);
  const kits = u.weaponKits;
  delete u.weaponKits;
  const variants = kits.map(kit=>variant(u,kit,ship));
  if (id === 'YMS_18') {
    // Share the Kämpfer chassis and ability grades without replacing prototype armaments.
    const authored = 'data/authored/units/MS_18E.json';
    const reference = readUnit(fs.existsSync(authored) ? authored : 'data/units/MS_18E.json').variants[0];
    for (const target of [u, ...variants.map(v=>v.unit)]) {
      inheritSystemStats(target, reference.unit);
      for (const key of ['combatRole','tackleGrade','tackleSkillConfigured','abilities','costBalance']) {
        if (key in reference.unit) target[key] = clone(reference.unit[key]);
        else delete target[key];
      }
    }
    for (const v of variants) v.cost = reference.cost;
  }
  if (u.formOnly && u.formOf && id.endsWith('_HADES')) {
    const base = readUnit('data/units/'+u.formOf+'.json').variants;
    inheritSystemStats(u,base[0].unit);
    for (const v of variants) {
      const normal = base.find(b=>b.id===v.id) ?? base[0];
      inheritSystemStats(v.unit,normal.unit);
      v.cost=normal.cost;
    }
  }
  stats.kits += variants.length;
  const doc = {id,defaultKit:kits[0].id,originalMod:{unit:id,file:u.source},animations,variants};
  const packed = formatJson(packResources(runtimeData(JSON.parse(JSON.stringify(doc)))));
  JSON.parse(packed);
  write(file, packed);
  const res = 'resources/units/' + id + '.tres';
  if (!fs.existsSync(res)) fs.writeFileSync(res,text('resources/units/MS_06K.tres').replaceAll('MS_06K',id));
  const icon = u.materials.icon;
  assert(icon,'Icon '+id);
  const entry = {id,wip:u.wip,name:u.name,tags:u.tags,unit_tags:u.unitTags,cost:u.stats.cost,icon,file:'res://'+file,
    kits:variants.map(v=>({id:v.id,name:v.name,cost:u.stats.cost+v.cost})),vehicle,role:u.combatRole,defaultKit:doc.defaultKit};
  const idx = catalog.units.findIndex(x=>x.id===id);
  if (idx<0) catalog.units.push(entry);
  else catalog.units[idx] = entry;
  const faction = u.tags.includes('EFSF')?'地球联邦军':'吉翁公国军';
  const v = variants[0];
  menu.units[id]={labels:[faction,u.tags[1]==='0079T2'?'UC_0079_T2':u.tags[1],ship?'舰船':aircraft?'飞机':u.unitTags.includes('MA')?'机动装甲':'机动战士'],
    adaptability:u.stats.adaptability,role:u.combatRole,parts:[],equipment:v.weapons.map(w=>w.name).join(' / '),
    bindings:Object.fromEntries(v.weapons.map(w=>[w.id,w.muzzle?.layer||'无']))};
  const ref = economy.unitOffer(id)?id:production.repairPriceReferences[id] || priceSibling(id);
  if (ref) {
    const kit=production.defaultKits[ref];
    const quote=economy.productionOffer(ref,kit,production,{[ref+'__'+kit]:{}});
    prices[id]={purchasePrice:quote.money,purchaseMaterials:quote.supplies};
    if (ref!==id) prices[id].reference=ref;
  } else stats.missingPrice.push(id);
}
for (const id of [...ids].sort()) if (!existing.has(id)) {
  try { convert(id); } catch(e) {console.error(id);throw e;}
}
// Re-read every ship's native armament, including legacy T1 ships shared across factions.
for (const entry of catalog.units.filter(item=>item.vehicle==='ship')) {
  const orig = source(entry.id);
  for (const [key,spec] of Object.entries(orig.weapons)) {
    const file='data/library/weapons/'+key+'/weapon.json';
    if (!fs.existsSync(file)) continue;
    const native=nativeWeapon(spec);
    const w=read(file);
    battery(w,native,orig);
    if (!w.turretTiming) continue;
    write(file,formatJson(w));
  }
}
catalog.units.find(v=>v.id==='MS_07B').kits.find(k=>k.id==='standard').cost=400;
write('data/catalog.json',JSON.stringify(catalog,null,2));
write('data/menu_reference.json',JSON.stringify(menu,null,2));
write('data/production_prices.json',JSON.stringify(prices,null,2));
installSpecialWeapons();
console.log({...stats,weapons:stats.weapons.size,batteries:stats.batteries.size});
