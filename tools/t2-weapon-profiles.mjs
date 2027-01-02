// Combat tuning for newly ported 0079 T2 / 0083 weapons. Use the game's
// T1 trigger, projectile and resource conventions, not damage per RTS action.
// Only transfer ballistics; keep the unit's muzzle, hand, animation and colours.
import assert from 'node:assert/strict';

const titles = {
  EF_GMRifle:['吉姆步枪','GM Rifle','ジム・ライフル'],
  EF_RX_78_3_BR:['G3专用光束步枪','G3 Custom Beam Rifle','G3専用ビーム・ライフル'],
  EF_GLine_HBR:['重光束步枪','Heavy Beam Rifle','ヘビー・ビーム・ライフル'],
  EF_BeamLancer_BF_B:['双刃光束长矛','Twin Beam Spear','ツイン・ビーム・スピア'],
  EF_BeamLancer_Double_DF:['双持光束长矛','Dual Beam Lances','二刀流ビーム・ランス'],
  EF_RGM_79HC_ShieldMG:['盾牌机枪','Shield Machine Gun','シールド・マシンガン'],
  ZN_MS_15B_ShieldRocket:['盾牌火箭弹','Shield Rockets','シールド・ロケット弾'],
  EF_Railgun_79_D_RG:['蓄力磁轨炮','Charge Railgun','チャージ・レールガン'],
  EF_Railgun_79_D_MS:['磁轨炮附属导弹','Railgun Missiles','レールガン付属ミサイル'],
  EF_RGC_83_DoubleBeamCannon:['双联光束加农炮','Twin Beam Cannons','二連装ビーム・キャノン'],
  EF_AquaMissileLauncher:['水中用导弹发射器','Aqua Missile Launcher','水中用ミサイル・ランチャー'],
  EF_HeatDagger_E:['热能匕首','Heat Dagger','ヒート・ダガー'],
  EF_BeamDagger_BF_B:['光束匕首','Beam Dagger','ビーム・ダガー'],
  EF_HSP_BF_B:['热能长矛','Heat Lance','ヒート・ランス'],
  EF_HypeBazooka_Double:['双持超级火箭筒','Dual Hyper Bazookas','ハイパー・バズーカ二挺'],
  EF_HypeBazooka_GP03S_Double:['双持折叠火箭筒','Dual Folding Bazookas','フォールディング・バズーカ二挺'],
  ZN_360mmBazookaKai_Double:['双持360mm火箭筒改','Dual 360mm Bazookas Kai','360mmバズーカ改二挺'],
  Common_ArmBeamSaber_B:['腕部光束军刀','Wrist Beam Saber','腕部ビーム・サーベル'],
  Common_ArmBeamSaber_XL_F_GP_03D:['大型光束军刀','Large Beam Saber','大型ビーム・サーベル'],
  EF_RX_78_4_HighMegaLauncher:['高能米加发射器','Mega Beam Launcher','メガ・ビーム・ランチャー'],
  EF_RX_80_PR_2_FrameLauncher_BR:['复合武装 · 光束步枪','Frame Launcher · Beam Rifle','複合装備・ビームライフル'],
  EF_RX_80_PR_2_FrameLauncher_MG:['复合武装 · 机枪','Frame Launcher · Machine Gun','複合装備・マシンガン'],
  EF_RX_80_PR_2_FrameLauncher_MS:['复合武装 · 导弹','Frame Launcher · Missiles','複合装備・ミサイル'],
  ZN_AMX_002_AntiShipMS:['反舰导弹','Anti-ship Missiles','対艦ミサイル'],
  ZN_MAM_07_AMS:['对空导弹','Anti-air Missiles','対空ミサイル'],
  ZN_MA_06_Leader:['海蛇电击器','Plasma Leader','プラズマ・リーダー'],
  Common_EyeFlash:['闪光弹','Flash','閃光弾'],
  Common_HandMS:['腕部导弹','Wrist Missiles','腕部ミサイル'],
  Common_HandMS_L:['左腕导弹','Left Wrist Missiles','左腕ミサイル'],
  ZN_YMS_15_ShieldMS:['盾牌针刺导弹','Shield Needle Missiles','ニードル・ミサイル'],
  ZN_Panzerfaust_Double:['双联甲拳弹','Dual Sturm Faust','ダブル・シュツルム・ファウスト'],
  EF_RAG_79_G1_HG:['鱼叉枪','Harpoon Gun','ハープーン・ガン'],
  EF_BeamSaber_Double_BBLDF:['双光束军刀','Dual Beam Sabers','二刀流ビーム・サーベル'],
  EF_RX_78GP02A_MRLS_L:['大型多联装火箭弹','Heavy MLRS','大型多連装ロケット弾'],
  EF_RX_78GP02A_MRLS_L_L:['左侧大型多联装火箭弹','Left Heavy MLRS','左大型多連装ロケット弾'],
  EF_RX_78GP02A_MRLS_S:['小型多联装火箭弹','Light MLRS','小型多連装ロケット弾'],
  EF_RX_81_GG:['碎击炮','Gatling Smasher','ガトリング・スマッシャー'],
  ZN_MSM_10_ChestBeam:['胸部米加粒子炮','Chest Mega Particle Cannons','胸部メガ粒子砲'],
  ZN_MS_14FS_BMG:['光束机枪','Beam Machine Gun','ビーム・マシンガン'],
  ZN_MS_14JG_BMG:['光束机枪','Beam Machine Gun','ビーム・マシンガン'],
  EF_RX_78GP02A_BeamBazooka:['光束火箭筒','Beam Bazooka','ビーム・バズーカ'],
  EF_RX_78GP04G_LBR_BMG:['长光束步枪（连射）','Long Beam Rifle (Burst)','ロング・ビーム・ライフル（連射）'],
  EF_FA_78_1_BR:['双管光束步枪','Twin Beam Rifle','二連装ビーム・ライフル']
};
const families = [
  [/^ZN_TwinBeamSword/,['光束薙刀','Beam Naginata','ビーム・ナギナタ']],
  [/^EF_RAG_79_Anchor/,['手部锚钩','Hand Anchor','ハンド・アンカー']],
  [/^EF_BeamPickaxe/,['光束镐','Beam Pick','ビーム・ピック']],
  [/^ZN_MS_15B_BeamLance|^ZN_YMS_15E_Lance_BF/,['光束骑枪','Beam Lance','ビーム・ランス']],
  [/Minigun$/,['加特林机枪','Gatling Gun','ガトリング・ガン']],
  [/LargeHeatHawk/,['大型热能斧','Large Heat Hawk','大型ヒート・ホーク']],
];

const fields = {beam:'BeamDamage',shell:'ShellDamage',beamAP:'BeamAPDamage',shellAP:'ShellAPDamage',
  melee:'CqbDamage',meleeBeam:'CqbBeamDamage',meleeShell:'CqbShellDamage',meleeAP:'CqbAPDamage'};

function damage(w, parts, dp, splash=0, areaDp=0, radius=0) {
  const native = w.nativePayload ??= {};
  for (const key of [...Object.values(fields),'ProjectileExplosionRange','ProjectileBlastRange']) delete native[key];
  for (const [key,value] of Object.entries(parts)) native[fields[key]]=value;
  native.DpDamage=dp;
  w.damage=w.damagePerShot=Object.values(parts).reduce((a,b)=>a+b,0);
  w.damageComponents=parts;
  w.damageProfile={direct:{components:{...parts},dp}};
  for (const k of ['explosionDamage','explosionDamageComponents','explosionDp','explosionInnerRadius',
    'explosionRadius','explosionEdgeMultiplier']) delete w[k];
  if (!splash) return;
  const components = {[w.type==='beam'?'beam':'shell']:splash};
  w.damageProfile.area={components,dp:areaDp};
  Object.assign(w,{explosionDamageComponents:components,explosionDamage:splash,explosionDp:areaDp,
    explosionRadius:radius,explosionInnerRadius:Math.round(radius*0.4),explosionEdgeMultiplier:0.2});
}

// Import-time defaults only. Preserve the damage type split, the authored
// number of hits (e.g. a triple thrust), and any edits made later in Godot.
export function tuneMeleeDamage(w) {
  if (w.id.startsWith('GBO2_Common_Kick_')) {
    w.preserveHeldWeapon=true;
    w.switchAnimation=false;
  }
  const unarmed=/^(CloseCombat_|Common_Cqb|Common_Push_|GBO2_Common_Kick_|EF_HarpoonGun_Cqb|ZN_MA_08_Shock)/.test(w.id);
  const polearm=/Javelin|Lance|Spear|TwinBeamSword|_HSP_/.test(w.id);
  const base=w.meleeCharge || polearm ? [30000,1250] : unarmed ? [15000,1000] : [20000,1000];
  const dual=unarmed ? [10000,750] : [15000,750];
  // A dual-wield weapon can alternate hands before striking with both.
  // Strip attachment names so "..._A__Armory_..._Double_..." stays a single hit.
  const clip=stage=>stage?.clip?.split('__')[0] ?? '';
  // DH and DHL use a dual grip but the source fires one blade at a time.
  // The editor can reuse the paired finisher with a fallback body pose on
  // rigs lacking a finisher clip. Keep the two original blade hits in that case.
  const simultaneous=stage=>stage===w.clashFinish && clip(stage)==='Common_Push_A' &&
    stage.strikes===2 && stage.swingEffects?.some(f=>f.endsWith('_R')) &&
    stage.swingEffects.some(f=>f.endsWith('_L')) ||
    clip(stage).startsWith('Common_Melee_Double_') &&
    !['Common_Melee_Double_H','Common_Melee_Double_H_L'].includes(clip(stage));
  const values=stage=>simultaneous(stage) ? dual : base;
  const source=w.damageComponents;
  const parts=power=>source.meleeBeam ? {melee:power/2,meleeBeam:power/2} :
    source.meleeAP ? {meleeShell:power/2,meleeAP:power/2} :
    source.meleeShell ? {melee:power/2,meleeShell:power/2} : {melee:power};
  const combos=w.combos ?? [];
  const [power,dp]=values(combos[0]);
  damage(w,parts(power),dp);
  for (const stage of [...combos,w.clashFinish,w.counter?.stage].filter(Boolean)) {
    const [hit,stagger]=values(stage);
    // Each blade of a spin sweeps a separate arc and records its own hits.
    if (stage.spinDegrees) { stage.strikes=1; stage.maxTargets=-1; }
    else if (simultaneous(stage)) stage.strikes=Math.max(2,stage.strikes ?? 1);
    const components=parts(hit);
    if (hit===power) delete stage.damageComponents;
    else stage.damageComponents=components;
    if ('cqbDamage' in stage) stage.cqbDamage=components.melee ?? 0;
    if ('cqbShellDamage' in stage) stage.cqbShellDamage=components.meleeShell ?? 0;
    if ('dpDamage' in stage || stagger!==dp) stage.dpDamage=stagger;
  }
  if (w.meleeCharge) {
    Object.assign(w.meleeCharge,{baseDamageMultiplier:1,baseDpMultiplier:1,damageMultiplier:2,fullDpMultiplier:1.4});
    w.damageProfile.charged={components:parts(power*2),dp:1750};
  }
  if (combos.length) {
    w.boostLungeHeat=25;
    w.boostLungeSpeedPercent=w.meleeCharge ? 112.5 : 75;
  }
}

function blade(w) {
  tuneMeleeDamage(w);
  w.tuning.interval=/GP_03D|AMX_002|MA_08_Shock/.test(w.id)?1.5:w.combos.length>=2?1:0.75;
  w.energyMode='none';
  w.infiniteAmmo=true;
}

function inherit(w, library, ref) {
  const base=library.get(ref);
  assert(base?.tuning && !base.importGroup, 'Missing reference '+ref);
  for (const k of ['template','category','type','parameters','fireMode','tuning','pellets','heat',
    'energyMode','infiniteAmmo','locksActions','mortar','guidance','trackingTime','lockSeconds']) {
    if (base[k]==null) delete w[k];
    else w[k]=structuredClone(base[k]);
  }
  for (const k of ['volley','burst','fireCycle','fireModeConfigured','reserve','reserveAmmo','ammoCapacity']) delete w[k];
  const original=w.projectile||{};
  w.projectile={...structuredClone(base.projectile),...original};
  if (!w.lockSeconds) delete w.projectile.homingTurnRate;
  if (!w.mortar && w.projectile.motion==='mortar') delete w.projectile.motion;
  if (w.calibratedMuzzle) Object.assign(w.projectile,{clipAtMuzzle:true,forwardOffset:0});
  if (w.projectile.trail?.kind==='beam' && /Yellow/i.test(original.texture)) {
    const yellow=library.get('ZN_LongRangeBeamSniperRifle').projectile.trail;
    if (yellow) w.projectile.trail=structuredClone(yellow);
  }
  w.icon=base.icon;
  w.sound??=base.sound;
  w.hitEffect??=base.hitEffect;
  w.muzzleEffects??=base.muzzleEffects;
  return base;
}

function rounds(w,n,gap) {
  if (n<=1) return;
  const barrels=w.muzzle?.mounts?.length||1;
  w.volley={count:n,interval:gap,schedule:Array.from({length:n},(_,i)=>({time:+(i*gap).toFixed(4),barrel:i%barrels}))};
  w.burst={count:n,interval:gap,cooldown:w.tuning.interval};
}
function ammo(w,mag,reload,cd,n=1,gap=0) {
  assert(mag>=n && reload>0 && cd>0,w.id);
  w.energyMode='magazine';
  w.infiniteAmmo=false;
  delete w.heat;
  Object.assign(w.tuning,{magazine:mag,reload,interval:cd});
  w.ammoCapacity=mag;
  rounds(w,n,gap);
}

function automatic(w,lib) {
  const id=w.id;
  const vulcan=id.startsWith('Common_DoubleVulcan');
  const gatling=/Minigun|_GG$/.test(id);
  const wrist=id==='EF_RX_78_NT_1_ArmMG';
  const heavy=id.includes('120mm');
  const double=id==='EF_100mmMG_Double';
  const ref=vulcan?'Common_DoubleVulcan_MS':heavy?'ZN_120mmMG':double?'EF_100mmMG':'EF_90mmMG';
  const base=inherit(w,lib,ref);
  const [d,dp,interval,mag,n,gap]=
    vulcan ? [350,35,0.125,16,16,0.1] :
    wrist ? [1000,75,0.1,30,10,0.1] :
    id==='EF_RX_81_GG' ? [900,50,1.2,60,12,0.075] :
    gatling ? [900,50,0.075,60] :
    double ? [1000,70,0.2,50,2,0.05] :
    id==='EF_LongRifle' ? [1350,90,1.5,36,12,0.125] :
    id==='EF_GMRifle' ? [1250,90,0.125,30] :
    /FrameLauncher_MG/.test(id) ? [750,55,0.125,40] :
    /ArmMG|ShieldMG|MSM_03C_MG/.test(id) ? [750,55,0.1,30] :
    [base.damage,base.nativePayload.DpDamage,base.tuning.interval,base.tuning.magazine];
  w.fireMode=n?'salvo':'auto';
  if (id==='EF_LongRifle') w.tuning.range=1800;
  const frame=id==='EF_RX_80_PR_2_FrameLauncher_MG';
  ammo(w,mag,vulcan?1:gatling||frame?3:2.5,interval,n,gap);
  damage(w,frame?{shell:475,shellAP:275}:{shell:d},dp);
}

// Per projectile, including the separate left/right and frame-launcher models.
const rifles = {
  ZN_MS_14_BR:[10000,350,0.75,35], ZN_MS_14_A_BR:[10000,350,0.75,35],
  EF_BeamRifleAuqa:[7000,312.5,0.75,30], EF_RMS_179_BR:[8500,325,0.75,30],
  EF_GLine_SBR:[8000,300,0.65,30], EF_GLine_HBR:[10500,375,0.85,40],
  EF_RX_78_3_BR:[11000,350,0.65,35], EF_RX_78_7_BR:[11500,350,0.65,35],
  EF_RX_78GP00_BR:[12000,375,0.75,40], EF_RX_78GP01_LBR:[13500,425,1,50],
  EF_RX_78GP04G_LBR:[13500,425,1,50], EF_RX_80_PR_2_FrameLauncher_BR:[9500,300,0.75,40],
  ZN_MSN_02_Head_BR:[8000,300,0.75,30], EF_FA_78_1_BR:[5500,175,0.8,40],
  EF_RX_78GP01_BR:[6500,200,0.85,40], EF_RX_78_6_BR:[4250,140,1,45],
  EF_FA_78_1B_BR:[3750,125,1,40], EF_FA_78_G_BR:[3250,100,1.2,45],
  ZN_YMS_15E_Lance_BR:[3250,120,1,40], EF_FF_X_II_BR:[4000,150,1,35],
  ZN_MA_06_BR:[5000,175,1,40], ZN_AGX_04_LBR:[2000,65,1.25,50],
  ZN_MS_17R_BR:[1750,60,1.25,45], EF_RX_78GP04G_LBR_BMG:[1750,60,1.25,45]
};
const irradiationPower = {
  ZN_AMX_002_MegaBeamCannon:50000, EF_Burstliner_BeamCannon:35000,
  EF_HFA_78_3_MegaBeamCannon_BurstMode:40000, ZN_MA_08_MegaBeamCannon:50000,
  ZN_MA_08_AA_BeamCannon:21000, ZN_MSM_10_HighBeamRifle:30000,
  EF_RX_78_4_HighMegaLauncher:40000, ZN_Skiure_BeamCannon:30000
};

function energy(w,lib) {
  const id=w.id, category=w.category;
  let n=w.volley?.count||1, gap=w.volley?.interval||0;
  let values, ref='EF_GroundTypeBeamRifle', area=0, radius=0, ap=0, windup=0.25;
  const irradiation=irradiationPower[id];
  const sniper=category==='sniper';
  const scattering=category==='beam_shotgun';
  const longRange=w.tuning.range;
  if (irradiation) {
    ref='EF_RX_77_4_BeamCannon';
    values=[irradiation/n,1050/n,w.tuning.interval,80];
    windup=0;
  } else if (sniper) {
    ref='EF_LongRangeBeamSniperRifle';
    windup=0;
    values=[15000/n,500/n,2.5,75];
    ap=5000/n;
  } else if (category==='remote') {
    ref='EF_BeamGun';
    values=[id.includes('MSN_02')?650:500,20,7,80];
    gap=Math.max(0.075,gap);
  } else if (scattering) {
    ref='EF_BeamSprayGun';
    values=[id.endsWith('FD')?1500:1250,90,1.25,45];
  } else if (category==='bazooka') {
    ref='ZN_BeamBazooka';
    values=[12000,500,1.75,65];
    area=4000; radius=180;
  } else if (category==='cannon'||category==='beam_cannon') {
    ref='EF_RX_77_4_BeamCannon';
    const large=/AMX_002|MA_08|GP03D|MegaBeam/.test(id);
    values=large?[18000,600,2.5,80]:[13000/n,450/n,1.5,55];
    ap=values[0]/4;
  } else if (rifles[id]) {
    if (id==='EF_RX_78_3_BR') ref='EF_RX_78_2_BR';
    values=rifles[id];
    if (id==='EF_FA_78_1_BR') { n=2;gap=0.075; }
  } else if (id==='ZN_MS_14FS_BMG') {
    values=[1750,65,0.125,7];
    windup=0;
  } else {
    ref='EF_BeamGun';
    if (category==='beam_spray') ref='EF_BeamSprayGun';
    if (n===1) values=id==='EF_BOWA_BeamGun'?[7000,312.5,0.75,30]:[5250,312.5,0.75,30];
    else if (n===2) values=[4000,175,0.85,35];
    else if (n===3) values=[2750,120,1,35];
    else if (n===4) values=[2250,90,1.25,40];
    else values=[2000,80,1.5,45];
  }
  const base=inherit(w,lib,ref);
  if (scattering) {
    Object.assign(w,{category,template:'beam_shotgun',pellets:8});
    Object.assign(w.projectile,{spreadDegrees:9,spreadAngle:4.5,speedVariation:0.05});
  }
  if (category==='remote') w.category=category;
  if (sniper) {
    w.scopeExtraPercent??=base.scopeExtraPercent;
    w.projectile.spreadAngle??=15;
    w.projectile.scopedSpreadAngle??=1;
  }
  if (irradiation) w.tuning.range=longRange;
  const [power,dp,cd,heat]=values;
  w.fireMode=irradiation?'charge':id==='ZN_MS_14FS_BMG'?'auto':'semi';
  w.tuning.interval=cd;
  w.tuning.windup=windup;
  if (rifles[id] && power>=9500) w.tuning.speed=2500;
  w.energyMode='heat';
  w.infiniteAmmo=true;
  w.heat={perShot:heat/n,recovery:7.5,overheatRecovery:10};
  w.reserveAmmo=Math.max(n*5,sniper?15:ref==='EF_BeamGun'||scattering?40:25);
  // Five full overheat cycles including cooling between bursts / auto shots.
  if (id==='ZN_MS_14JG_BMG' || id==='ZN_MS_14FS_BMG') {
    w.reserveAmmo=lib.get(id)?.reserveAmmo ?? 5*(id==='ZN_MS_14JG_BMG'?14:17);
  }
  if (['ZN_MS_14JG_BMG','ZN_MS_14FS_BMG','EF_RX_78GP04G_LBR_BMG','ZN_AGX_04_LBR','ZN_MS_17R_BR'].includes(id)) {
    w.visualFx={shot:'beam_gun',fire:'beam',impact:'beam_gun'};
    w.icon=lib.get('EF_BeamGun').icon;
    if (/Yellow/.test(w.projectile.texture)) w.beamColor='Yellow';
  }
  if (irradiation) {
    // The charged shot path otherwise applies the old 1.5x multiplier again.
    w.fullCharge={damage:power,damageComponents:{beam:power},dpDamage:dp,heat:{perShot:heat/n}};
    if (id!=='ZN_MA_08_AA_BeamCannon') {
      w.irradiation={duration:n/10,ticks:n};
      w.beamColor??='Pink';
      w.heat.perShot=w.fullCharge.heat.perShot=heat;
      w.reserveAmmo=5;
      n=1;
    }
  }
  rounds(w,n,n>1?Math.max(0.05,gap):0);
  damage(w,ap?{beam:power-ap,beamAP:ap}:{beam:power},dp,area,area?200:0,radius);
}

function missiles(w,lib) {
  const id=w.id;
  // The container's 144 RTS submunitions are represented by 24 projectiles.
  const count=Math.min(24,w.volley?.count||1);
  const gap=Math.max(0.075,Math.min(0.3,w.volley?.interval||0.1));
  const handheld=/AquaMissileLauncher|Railgun/.test(id);
  inherit(w,lib,handheld?'EF_GroundTypeMissileLauncher':'ZN_MSM_04_MS');
  // The FA chest bank fires the outer pair, then the inner pair. The
  // separate FA-78-1B LMS has its own backpack sprite and remains there.
  if (/^EF_(?:FA_78_(?:1|1B|3|G)_MS|FA_78_1B_MoveShoot|HFA_78_3_BodyMS)$/.test(id)) {
    w.muzzle={mounts:[8,-8,3,-3].map(x=>({bone:'Body',offset:{x,y:5}}))};
    w.calibratedMuzzle=true;
  }
  if (id==='EF_RX_80_PR_2_FrameLauncher_MS') {
    ammo(w,8,4,5,4,0.15);
    damage(w,{shell:2500},100,625,100,105);
    return;
  }
  const [direct,dp,splash,radius] =
    /AntiShip|MRLS_L/.test(id) ? [4500,225,1500,135] :
    count===1 ? [6500,350,2500,150] :
    count===2 ? [3500,200,1750,125] :
    count<=4 ? [2250,125,850,100] :
    count<=8 ? [1500,90,600,85] :
    count<=12 ? [1000,75,350,75] : [750,45,250,65];
  ammo(w,count*(count<=4?3:count<=12?2:1),3.5,count>12?7:5,count,gap);
  damage(w,{shell:direct},dp,splash,dp/2,radius);
}

function ordnance(w,lib) {
  const id=w.id, n=w.volley?.count||1;
  if (w.category==='nuke') {
    inherit(w,lib,'EF_HypeBazooka');
    w.category='nuke';
    w.tuning.windup=0.75;
    w.tuning.speed=950;
    w.tuning.range=2250;
    ammo(w,n,30,15,n,0.3);
    w.reserveAmmo=n;
    damage(w,{shell:0},0,n===1?40000:15000,1000/n,n===1?425:260);
  } else if (id==='ZN_Panzerfaust_Double') {
    inherit(w,lib,'ZN_Panzerfaust');
    ammo(w,2,3.5,1,2,0.2);
    damage(w,{shell:6000},300,6000,300,156);
  } else if (/_GL$|ArmGL|ArmGrenadeLauncher/.test(id)) {
    inherit(w,lib,'EF_HypeBazooka');
    w.category='grenade_launcher';
    w.tuning.windup=0;
    w.tuning.speed=1250;
    ammo(w,n,3,1,n,0.15);
    damage(w,{shell:n===1?3500:2500},200,n===1?3500:1250,150,105);
  } else if (w.category==='bazooka') {
    const heavy=id.includes('880mm'), short=id.includes('Short');
    inherit(w,lib,'EF_HypeBazooka');
    ammo(w,n>1?n*3:heavy?3:5,3.5,n>1||heavy?2.5:1.5,n,0.15);
    damage(w,{shell:n>1?12000/n:heavy?10500:short?7000:8000},n>1?700/n:heavy?575:450,
      n>1?3000/n:heavy?3000:2000,n>1?500/n:450,heavy?180:155);
  } else if (w.category==='grenade'||id.startsWith('Common_Grenade')) {
    inherit(w,lib,'Common_Grenade_A');
    ammo(w,2,2,2.5);
    const d=id.endsWith('Burned')?3000:4000;
    damage(w,{shell:d},300,d,300,150);
  } else if (w.category==='shell_shotgun') {
    inherit(w,lib,'ZN_Shotgun');
    w.pellets=8;
    w.projectile.spreadAngle=w.projectile.spreadDegrees/2;
    ammo(w,n===1?5:6,2,n===1?1:1.75,n,0.25);
    const d=n===1?650:450;
    damage(w,{shell:d,shellAP:d},n===1?300:150);
  } else if (w.category==='sniper') {
    inherit(w,lib,'ZN_135mmAntiShipSniper');
    ammo(w,5,2,3);
    damage(w,{shell:7500,shellAP:2500},400);
  } else if (id==='EF_Railgun_79_D_RG'||id==='ZN_YMS_16M_Cannon_AP') {
    inherit(w,lib,'EF_180mmCannon');
    ammo(w,3,3.5,1.5);
    damage(w,{shell:7500,shellAP:2500},625);
    if (id==='EF_Railgun_79_D_RG') {
      w.tuning.windup=0;
      w.fireMode='charge';
      w.chargeSeconds=2;
      w.energyMode='hybrid';
      w.reserveAmmo=15;
      w.heat={perShot:50,fullCharge:90,recovery:7.5,overheatRecovery:10};
      // Charged rounds skip both 1.25 lifetime factors in Launcher.flight_lifetime.
      // Keep the normal shot's travel distance at 1.25 times its speed.
      const components={shell:11250,shellAP:3750};
      w.fullCharge={damage:15000,damageComponents:components,dpDamage:950,
        speed:w.tuning.speed*1.25,lifetime:w.tuning.lifetime*1.25,spread:0.15,visualFx:{railCharged:true}};
      w.damageProfile.charged={components:{...components},dp:950};
      w.visualFx={shot:'railgun',fire:'railgun',impact:'railgun'};
    }
  } else if (w.category==='mortar' && id!=='Common_DoubleCannon_NoStop') {
    const pair=id.includes('Double');
    const base=inherit(w,lib,pair?'Common_MortarDouble':'Common_Mortar');
    w.projectile=structuredClone(base.projectile);
    damage(w,{shell:0},0,base.explosionDamage,base.explosionDp,base.explosionRadius);
  } else if (w.category==='cannon'||id==='Common_DoubleCannon_NoStop') {
    const pair=id==='Common_DoubleCannon_NoStop';
    const base=inherit(w,lib,pair?'Common_DoubleCannon':'Common_Cannon');
    w.stopToFireDuration=0;
    w.projectile=structuredClone(base.projectile);
    ammo(w,pair?6:3,3.5,3,pair?2:1,0);
    damage(w,{shell:0},0,base.explosionDamage,base.explosionDp,base.explosionRadius);
  } else if (id==='ZN_MA_06_Leader'||id==='Common_EyeFlash') {
    inherit(w,lib,'EF_90mmMG');
    w.category='other';
    w.fireMode='semi';
    w.tuning.range=id==='Common_EyeFlash'?450:850;
    ammo(w,1,5,2);
    damage(w,{shell:id==='Common_EyeFlash'?500:2500},750);
  } else if (id==='EF_RAG_79_G1_HG') {
    inherit(w,lib,'EF_100mmMG');
    w.category='other';
    w.fireMode='semi';
    ammo(w,6,2.5,1.25,2,0.15);
    damage(w,{shell:3500},250);
  } else {
    assert(w.category==='missile'||/HandMS|ShieldMS|AntiShipMS|MRLS/.test(id),'Unclassified '+id);
    missiles(w,lib);
  }
}

// Selection and recovery are independent of firing cadence. The RTS data
// describes whole attack orders, not how long a player takes to draw a gun.
export function tuneT2Handling(w) {
  if (w.importGroup!=='0079T2' || w.turretTiming) return;
  const t=w.tuning;
  if (w.type==='melee') {
    const heavy=/GP_03D|AMX_002|MA_08_Shock/.test(w.id);
    t.switchTime=heavy?0.6:0.45;
    // Actual seconds after the hit window. Preserve the authored clip length
    // so the pose sampler can retime the return without cutting off the end.
    const first=w.combos[0];
    t.returnTime=Math.max(heavy?0.95:0.75, +((first.animationDuration-first.hitEnd)*0.75).toFixed(4));
    return;
  }
  const heavy=['bazooka','sniper','nuke','mortar','cannon'].includes(w.category) ||
    w.irradiation || /Two_Handed/.test(w.clip||'');
  const fixed=w.switchAnimation===false || t.switchTime===0.1 || w.category==='remote' ||
    /^(Common_Arm|Common_EyeFlash|EF_RX_78_NT_1_ArmMG|EF_RX_81_GG|EF_GP_03D_MSL_|ZN_MA[NM]?_|ZN_MSM_|ZN_MSN_|ZN_ChestBeamGun)|_Shield(MG|BeamGun)$/.test(w.id);
  if (fixed) w.switchAnimation=false;
  t.switchTime=fixed?(heavy?0.5:0.35):(heavy?0.65:0.55);
  if (w.clip && !w.irradiation && !w.mortar) t.returnTime=heavy?0.35:0.25;
}

// Only the Arm family. Hand cannons, underslung launchers and rifles keep their profiles.
export function tuneWristBurst(w) {
  const id=w.id;
  const mg=/_ArmMG$/.test(id);
  const beam=id==='Common_ArmBR_Pink';
  if (!mg && !beam && !['Common_ArmGL','Common_ArmGL_L','Common_ArmGrenadeLauncher'].includes(id)) return;
  delete w.volley;
  const count=mg?10:2;
  const interval=mg||beam?0.1:0.15;
  w.fireMode='salvo';
  w.fireModeConfigured=true;
  w.burst={count,interval,cooldown:mg?0.9:w.tuning.interval};
  w.ammoCapacity=mg?30:beam?20:6;
  w.tuning.magazine=beam?0:w.ammoCapacity;
  w.reserveAmmo=beam?20:w.ammoCapacity*3;
  if (beam) w.heat.perShot=30;
}

export function tuneT2Weapons(weapons,library) {
  for (const w of weapons) {
    if (w.id==='EF_RX_79_BD_ChestMG') {
      w.fireMode='auto';
      w.fireModeConfigured=true;
      for (const k of ['fireCycle','volley','burst']) delete w[k];
      continue;
    }
    if (w.importGroup!=='0079T2') {
      // Keep T1 presets intact. These three older resources still have
      // generic machine-gun or rifle values in the shared library.
      if (w.id==='EF_HyperBeamRifle') {
        damage(w,{beam:11500},350);
        Object.assign(w.tuning,{interval:0.65,speed:2500});
        w.heat.perShot=35;
      } else if (w.id==='Common_ArmBR_Pink') {
        w.category='beam_gun';
        w.template='beam_gun_single';
        w.visualFx={shot:'beam_gun',fire:'beam',impact:'beam_gun'};
        damage(w,{beam:3000},110);
        w.heat.perShot=30;
      } else if (w.id==='Common_ArmGL'||w.id==='EF_HarpoonGun') {
        const launcher=w.id==='Common_ArmGL';
        inherit(w,library,launcher?'EF_HypeBazooka':'EF_100mmMG');
        w.category=launcher?'grenade_launcher':'other';
        w.fireMode='semi';
        w.tuning.windup=0;
        ammo(w,6,2.5,1.25,2,0.15);
        if (launcher) damage(w,{shell:2500},200,1250,150,105);
        else damage(w,{shell:3500},250);
      }
      tuneWristBurst(w);
      continue;
    }
    const title=titles[w.id] || families.find(([pattern])=>pattern.test(w.id))?.[1];
    if (title) {
      w.name=title[0];
      w.localization=Object.fromEntries(['zh','en','ja'].map((lang,i)=>[lang,{name:title[i]}]));
    }
    if (w.type==='melee') blade(w);
    else if (w.type==='beam'||w.category==='beam_cannon') energy(w,library);
    else if ((w.category==='machine_gun' && w.id!=='Common_ArmGL_L') || ['EF_LongRifle','EF_RX_81_GG'].includes(w.id)) automatic(w,library);
    else ordnance(w,library);
    tuneT2Handling(w);
    tuneWristBurst(w);
    if (w.calibratedMuzzle && w.projectile) Object.assign(w.projectile,{clipAtMuzzle:true,forwardOffset:0});
    const t=w.tuning;
    if (t.speed>0) t.lifetime=Math.max(t.lifetime||0,t.range/t.speed);
    assert(w.damage>0||w.explosionDamage>0,'No damage '+w.id);
  }
}
