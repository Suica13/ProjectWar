// Coordinates are in the unscaled frame, relative to its centre. The visual
// applies attachment, rotation and scale once, including during an attack.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const tips = JSON.parse(fs.readFileSync(new URL('./t2-muzzle-points.json', import.meta.url)));
const mounted = {
  'FA-78NT-1_Cannon_1.png': [[0,-13.5]],
  'FA_78_1_Cannon_FA_1.png': [[0,-13.5]],
  'FA_78_1B_Cannon_1.png': [[0,-14.5]],
  'FA_78_2_BeamCannon_1.png': [[0,-15.5]],
  'FA_78_3_BeamCannon_1.png': [[13,-13]],
  'FA_78_G_Cannon_1.png': [[0,-13.5]],
  'HFA-78-3_CrotchBeamCannon_1.png': [[15,-47],[-15,-47]],
  'HFA-78-3_BackBeamCannon_1.png': [[18,-33]],
  'MAN_08_BeamCannon_1.png': [[0,-19.5]],
  'MS_09_K_1_Cannon_1.png': [[1,-19]],
  'MS_09_K_2_Cannon_1.png': [[0.5,-19],[3.5,-17]],
  'MS_14C_Cannon_1.png': [[0,-17.5]],
  'MS_15C_Cannon_1.png': [[7,-5],[-7,-5]],
  'RB_79_LateType_Cannon_1.png': [[0,-51.5]],
  'RGC_80_Cannon_1.png': [[0,-17.5]],
  'RGC_80S_Cannon_1.png': [[0,-17.5]],
  'RGC-80_TB_Cannon_1.png': [[0,-17.5]],
  'RGC-80_WD_Cannon_1.png': [[-1,-13]],
  'RGC_83_BeamCannon_1.png': [[6.5,-9],[-6.5,-9]],
  'RX_77D_Cannon_1.png': [[6,-14],[-6,-14]],
  'RX-77D_WD_Cannon_1.png': [[6,-14],[-6,-14]],
  'RX_77_4_BeamCannon_1.png': [[6,-15]],
  'RX_78GP03D_MegaBeamCannon_1.png': [[27,-120]],
  'RX_78_6_Cannon_1.png': [[8,-10],[-8,-10]],
  'RX_81_CN_1.png': [[8,-15.5]],
  'RX_81FC_BeamCannon_1.png': [[6,-5],[-6,-5]],
  'RX_81_GG_1.png': [[10,-6],[-10,-6]],
  'YMS_16M_Cannon_2.png': [[0,-117]]
};

// These blades are diagonal, partly unlit, or have a coloured marker near
// the hilt. A bounding box around saturated pixels would follow the handle.
const edges = {
  'EF_HSP_1.png': [22,-21,-14,15],
  'EF_HeatDagger.png': [5,-1,-5,9],
  'ZN_LargeHeatHawk_Half.png': [-3,-27,-3,-10],
  'ZN_HeatSaber_Blue.png': [-1,-24,-1,15,'51bfff'],
  'ZN_HeatSaber.png': [-1,-24,-1,15]
};

// The three integral barrels of the Pale Rider use the same sheet as the
// already authored normal form. Keep the offset ports when HADES activates.
const ports = {
  EF_RX_80_PR_2_FrameLauncher_MG: [-2,-16],
  EF_RX_80_PR_2_FrameLauncher_MS: [3,-14],
  EF_RX_80_PR_2_FrameLauncher_BR: [0,-20.5]
};

function enableFor(layer, ids, stowed = false) {
  const cond = layer.visibleWhen ||= {};
  delete cond.weaponDisplayIndex;
  cond.heldWeapon = stowed ? {not:ids} : ids;
  layer.equipmentOwners = ids;
}
function tubes(layers, weapon) {
  const twin = weapon.id.endsWith('_Double');
  if (twin) {
    weapon.tuning.magazine = weapon.ammoCapacity = 2;
    weapon.individualTubes = true;
  }
  const parts = layers.filter(l=>l.name.startsWith(weapon.id));
  for (const layer of parts) {
    const stowed = layer.name.includes('_NotUsing');
    const left = layer.name.endsWith('_L');
    enableFor(layer, [weapon.id], stowed);
    layer.ammoWeapon = weapon.id;
    layer.ammoState = layer.name.includes('_Used') ? 'empty' : 'loaded';
    if (twin && !left) layer.ammoMinimum = 2;
    if (!stowed) continue;
    const spent = parts.find(l=>l.name.includes('_Used') && l.name.endsWith('_L')===left);
    if (spent) layers.push({...structuredClone(layer), name:layer.name+'_Empty', texture:spent.texture, ammoState:'empty'});
  }
}

const grenadeGuns = new Set(['EF_90mmMG_79D','EF_RGM_79S_MG','ZN_MMP80MG_Kai','ZN_120mmMGWithGrenadeLauncher']);
function underbarrel(gun, mod, library) {
  // Greed exports only the first projectile of mixed bursts.
  const file = path.join(mod,'Units/BattleUnits/Weapon/Shell',gun.id+'.gw');
  const source = fs.readFileSync(file,'utf8').split('[projectile_'+gun.id+'_Projectile_GD]')[1]?.split(')')[0];
  assert(source, 'Missing grenade projectile for '+gun.id);
  const payload = Object.fromEntries([...source.matchAll(/\b(\w+)\s*[:=]\s*([\d.]+)/g)]
    .filter(m=>/^[A-Z]/.test(m[1])).map(m=>[m[1],Number(m[2])]));
  assert(payload.ShellDamage && payload.DpDamage && payload.ProjectileExplosionRange);
  const gl = library.get('Common_ArmGL');
  return {
    id:gun.id+'_GL', importGroup:'0079T2', name:'机枪下挂榴弹', icon:gl.icon,
    localization:{zh:{name:'机枪下挂榴弹'},en:{name:'Underbarrel Grenade Launcher'},ja:{name:'銃身下部グレネードランチャー'}},
    template:'bazooka_single',type:'shell',category:'bazooka',slot:'primary',parameters:{kind:'bazooka'},
    clip:gun.clip,displayIndex:gun.displayIndex,level:gun.level,fireMode:'semi',
    tuning:{magazine:1,reload:3,interval:0.5,windup:0,switchTime:0.25,speed:payload.ProjectileSpeed*20,range:1500,lifetime:1.5},
    damage:payload.ShellDamage,damagePerShot:payload.ShellDamage,damageComponents:{shell:payload.ShellDamage},
    nativePayload:payload,partBreakModifier:payload.PartBreakModifier,
    targetModifiers:{air:payload.AntiAir,water:payload.AntiAqua,ground:payload.AntiLand,space:payload.AntiSpace},
    explosionRadius:payload.ProjectileExplosionRange*2.6,hitEffect:'Explosion_Hit_1_S',
    muzzleEffects:['BZ_Fire_1_S'],sound:{file:'res://assets/sounds/Missile_1.ogg',volume:0.25},
    projectile:{texture:'res://assets/projectiles/Bazooka_1.png',scale:0.75,speed:payload.ProjectileSpeed,rotation:0},
    requiredParts:gun.requiredParts,muzzle:structuredClone(gun.muzzle)
  };
}

function assignCannon(layers, w) {
  if (!/Cannon|Mortar|EF_RX_81_GG/.test(w.id)) return;
  const mounts = [];
  for (const l of layers) {
    if (!mounted[l.texture] || l.hidden) continue;
    if (l.texture.startsWith('HFA-') && l.texture.includes('Back')!==w.id.includes('Mega')) continue;
    for (const [x,y] of mounted[l.texture]) mounts.push({layer:l.name,point:{x,y}});
  }
  if (!mounts.length) return;
  if (mounts[0].layer==='BeamCannon_1') mounts.reverse();
  if (mounts.length===2 && w.muzzle?.mounts?.[0]?.offset?.x<0) mounts.reverse();
  w.muzzle = mounts.length===1 ? mounts[0] : {mounts};
}

// Built-in ports are measured on the actual sprite in its firing pose. Body
// space offsets cannot follow a swinging wrist, or the angle of a shield.
function integratedPorts(u, w, find) {
  const id=w.id;
  function port(layer,x,y) {
    assert(find(layer),u.id+' '+id+' needs '+layer);
    return {layer,point:{x,y}};
  }
  let mounts;
  if (id==='EF_RX_81_MS' && find('Body_MS')) {
    mounts=[port('Body_MS',8,12),port('Body_MS',-8,12)];
    w.requiredParts=['backpack'];
  } else if (/Shield(MS|Rocket|BeamGun|MG)$/.test(id)) {
    const shield=find('Shield');
    assert(shield?.bone==='LeftArm' && u.shield.hp>0,u.id+' '+id);
    const [half,y]=shield.texture==='EF_HCShield.png'?[4,-16]:
      shield.texture==='ZN_MS_15Kg_Shield.png'?[2,-13.5]:
      shield.texture==='ZN_MS_15B_Shield.png'?[3,-3.5]:[3,-5.5];
    mounts=id.endsWith('BeamGun')?[port('Shield',-2,y)]:[port('Shield',-half,y),port('Shield',half,y)];
    w.requiredParts=['leftArm'];
    w.requiresIntactShield=true;
  } else if (u.id==='MSM_04G' && ['ZN_MSM_04G_HG','Common_MortarDouble_Bombing_Shell'].includes(id)) {
    mounts=[port('ArmR',12.5,-44),port('ArmL',-12.5,-44)];
    w.requiredParts=[];
    w.anyParts=['leftArm','rightArm'];
  } else if (/^ZN_(MS_06Z|MSN_01|MSN_02)_BG$/.test(id)) {
    const [x,y]=u.id==='MSN_02'?[12,-31]:[3.5,-21];
    mounts=[0,-1,1,-2,2].map(dx=>port('ArmR',x+dx,y+Math.floor(Math.abs(dx)/2)));
  } else {
    const points={
      ZN_MSM_07_BG:['ArmR',0,u.id.endsWith('CharCustom')?-16:-17],
      ZN_MSM_07E_BG:['ArmR',0,-17],
      ZN_MSM_03C_BG:['ArmR',6,-35.5], ZN_MSM_03C_AMS:['ArmL_2',-9,-31.5],
      ZN_MS_21C_MG:['ArmR',5.5,-23],
      Common_ArmMG:['ArmR',u.id==='RX_78NT_1_FA'?2.5:5,u.id==='RX_78NT_1_FA'?-14:-15],
      Common_ArmGrenadeLauncher:['ArmR',5.5,-15],
      Common_HandMS:['ArmR',5.5,-15],Common_HandMS_L:['ArmL',-7,-16],
      ZN_MS_06D_HandMS:['ArmL',-6,-15],
      Common_ArmGL_L:['ArmL',-1,-14], EF_RAG_79_G1_HG:['ArmGunL',-5,-18],
      EF_RX_78_NT_1_ArmMG:['ArmL_Weapon2',-1,-21.5]
    };
    if (!Object.hasOwn(points,id)) return false;
    const spec=points[id];
    mounts=[port(...spec)];
    w.requiredParts=[spec[0].includes('L')?'leftArm':'rightArm'];
    if (id==='EF_RX_78_NT_1_ArmMG') {
      // Only the left forearm has this alternate; the right carries the twin rifle.
      enableFor(find('ArmL'),[id],true);
      enableFor(find('ArmL_Weapon2'),[id]);
      find('ArmL_Weapon2').requiredParts=['leftArm'];
    }
  }
  w.muzzle=mounts.length===1?mounts[0]:{mounts};
  return true;
}

export function bindT2Weapons(u, weapons, kit, library, mod) {
  const layers = u.layers;
  const active = l=> !l.hidden && (!l.visibleWhen?.kit || [l.visibleWhen.kit].flat().includes(kit));
  const find = name=>layers.find(l=>l.name===name && active(l));
  // The launcher and railgun in this kit reference the very same two sprites.
  if (find('EF_Railgun_79_D_RG') && find('EF_Railgun_79_D_MS')) {
    for (const suffix of ['', '_NotUsing']) {
      const duplicate=find('EF_Railgun_79_D_MS'+suffix);
      if (duplicate) layers.splice(layers.indexOf(duplicate),1);
    }
  }
  if (['MS_06Z','MSN_01'].includes(u.id)) {
    const right=find('ArmR_2');
    right.bone='RightArm';
    right.requiredParts=['rightArm'];
  }
  const heat = weapons.filter(w=>w.type==='melee' && (w.id.includes('Heat') || w.id==='EF_HSP_BF_B'));
  for (const l of layers.filter(active)) {
    if (!/Arm|Weapon/.test(l.bone) || /NotUsing|^Body_/.test(l.name) || !/Heat(Hawk|Sword|Saber|Dagger)|EF_HSP_1/.test(l.texture)) continue;
    const idx = l.visibleWhen?.weaponDisplayIndex;
    const owners = heat.filter(w=>idx==null || [w.displayIndex,...w.combos.map(c=>c.displayIndex)].some(d=>[idx].flat().includes(d)));
    if (!owners.length) continue;
    l.equipmentOwners = owners.map(w=>w.id);
    (l.visibleWhen ||= {}).heldWeapon = l.equipmentOwners;
    const stowed = find(l.name+'_NotUsing');
    if (stowed) enableFor(stowed,l.equipmentOwners,true);
    for (const w of owners) if (edges[l.texture]) w.heatEdge = edges[l.texture];
  }
  for (const gun of weapons.filter(w=>grenadeGuns.has(w.id))) {
    if (!weapons.some(w=>w.id===gun.id+'_GL')) weapons.push(underbarrel(gun,mod,library));
  }
  for (const w of weapons) {
    if (w.id.startsWith('ZN_Panzerfaust')) tubes(layers,w);
    if (w.id==='EF_RX_78GP02A_BeamBazooka' && find(w.id)) enableFor(find(w.id),[w.id]);
    if (w.id==='EF_RX_78_4_HighMegaLauncher' && find(w.id)) {
      enableFor(find(w.id),[w.id]);
      enableFor(find('Body_HighMegaLauncher'),[w.id],true);
      w.readyDisplayIndex = w.displayIndex = 2;
      w.muzzle = {layer:w.id};
    }
    if (w.id==='EF_HarpoonGun') {
      for (const l of layers.filter(l=>l.name.startsWith(w.id))) enableFor(l,[w.id],l.name.includes('NotUsing'));
    }
    if (find(w.id+'_Attack') && find(w.id+'_Idle')) {
      enableFor(find(w.id+'_Attack'),[w.id]);
      enableFor(find(w.id+'_Idle'),[w.id]);
      const stored = find(w.id+'_NotUsing');
      if (stored) enableFor(stored,[w.id],true);
    }
    if (w.id==='EF_RX_78GP00_BR' && find('Gun_1')) {
      enableFor(find('Gun_1'),[w.id]);
      if (find('Gun_0')) enableFor(find('Gun_0'),[w.id],true);
      w.muzzle = {layer:'Gun_1',point:{x:1,y:-54}};
    }
    if (w.id==='EF_BeamRifleAuqa') {
      for (const l of layers.filter(l=>l.name.startsWith(w.id+'_'))) {
        enableFor(l,[w.id],l.name.includes('NotUsing'));
        l.visibleWhen.submerged = l.name.includes('_Aqua');
      }
      w.muzzle = {layer:w.id+'_Ground',submergedLayer:w.id+'_Aqua',point:{x:-0.5,y:-24}};
    }
    assignCannon(layers,w);
  }
  // A physical weapon and its auxiliary barrels share one hand and one holster.
  const groups = [
    ...(['RX_81','RX_81ST','RX_81LA','RX_81FC'].includes(u.id)
      ? [['EF_HypeBazooka'],['EF_HypeBazookaKai'],['EF_GLine_SBR'],['EF_GLine_HBR']] : []),
    ['EF_Railgun_79_D_RG','EF_Railgun_79_D_MS'],
    ['EF_FA_78_2_FrameLauncher_MG','EF_FA_78_2_FrameLauncher_GL'],
    ['EF_RX_80_PR_2_FrameLauncher_MG','EF_RX_80_PR_2_FrameLauncher_BR','EF_RX_80_PR_2_FrameLauncher_MS'],
    ['EF_RX_78GP04G_LBR','EF_RX_78GP04G_LBR_BMG'],
    ...[...grenadeGuns].map(id=>[id,id+'_GL'])
  ];
  for (const ids of groups) {
    const group = weapons.filter(w=>ids.includes(w.id));
    const held = find(ids[0]);
    if (!held || !group.length) continue;
    const owners = group.map(w=>w.id);
    enableFor(held,owners);
    const stowed = find(held.name+'_NotUsing');
    if (stowed) enableFor(stowed,owners,true);
    for (const w of group) {
      w.muzzle = {layer:held.name};
      w.requiredParts = held.requiredParts || ['rightArm'];
      w.readyDisplayIndex = w.displayIndex = group[0].displayIndex;
    }
  }
  for (const w of weapons) {
    if (w.type==='melee' || !w.muzzle) continue;
    if (['Common_ArmMG','Common_ArmBR_Pink','Common_ArmGL'].includes(w.id) && find('ArmR')) {
      const paired=!!(u.weapons[w.id+'_L'] && find('ArmL'));
      const [x,y]=/^RX_78_[4567]|^RX_80PR|^FA_78_3/.test(u.id) ? [1,-14] :
        u.id==='RX_78NT_1_FA' ? [2.5,-14] : [u.id==='AGX_04'?4.5:5.5,-15];
      const right={layer:'ArmR',point:{x,y}};
      w.muzzle=paired ? {mounts:[{layer:'ArmL',point:{x:-x,y}},right]} : right;
      w.requiredParts=paired ? [] : ['rightArm'];
      if (paired) {
        w.anyParts=['leftArm','rightArm'];
        w.symmetricWrist=true;
        w.clip=null;
      }
      w.calibratedMuzzle=true;
      w.flashAdvance=0;
      Object.assign(w.projectile,{clipAtMuzzle:true,forwardOffset:0});
      continue;
    }
    if ((w.importGroup==='0079T2' || w.id==='ZN_MS_06D_HandMS') && integratedPorts(u,w,find)) {
      w.calibratedMuzzle=true;
      w.flashAdvance=0;
      continue;
    }
    const mounts = w.muzzle.mounts || [w.muzzle];
    if (['EF_Minigun','EF_FA_78_1_BR','EF_FA_78_G_BR'].includes(w.id) && find(w.id)) {
      // Greed sometimes resolves only the first barrel of a fixed pair.
      for (const m of mounts) if (!m.layer) { m.layer=w.id; delete m.bone; delete m.offset; }
    }
    if (w.id==='EF_FA_78_1B_BR' && find('ArmR')) {
      const triple = [[7,-21],[9,-19],[10,-18]];
      w.muzzle.mounts = triple.map(([x,y])=>({layer:'ArmR',point:{x,y}}));
    } else if (!mounts.length || !mounts.every(m=>{
      const l = find(m.layer);
      return l && (tips[l.texture] || mounted[l.texture] || m.submergedLayer || m.layer==='Gun_1');
    })) continue;
    for (const m of w.muzzle.mounts || [w.muzzle]) {
      const tip = ports[w.id] || tips[find(m.layer).texture];
      if (tip) m.point = {x:tip[0],y:tip[1]};
    }
    w.calibratedMuzzle = true;
    w.flashAdvance = 0;
    if (w.projectile) Object.assign(w.projectile,{clipAtMuzzle:true,forwardOffset:0});
  }
}
