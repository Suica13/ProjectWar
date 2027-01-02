// Apply after normal T2 resource packing. No dependency on the original MOD for reruns.
import fs from 'node:fs';
import {formatJson} from './unit-resources.mjs';
import {tuneWristBurst} from './t2-weapon-profiles.mjs';

const file = id => 'data/library/weapons/'+id+'/weapon.json';
const read = path => JSON.parse(fs.readFileSync(path,'utf8'));
function write(path, value) {
  const before=fs.existsSync(path)?fs.readFileSync(path,'utf8'):'';
  if(before && JSON.stringify(JSON.parse(before))===JSON.stringify(value))return;
  fs.mkdirSync(path.slice(0,path.lastIndexOf('/')),{recursive:true});
  fs.writeFileSync(path,formatJson(value)+'\n');
}
const patch = (id,edit) => {const w=read(file(id));edit(w);write(file(id),w);};
function copy(base,id,zh,en,ja,edit) {
  const w=read(file(base));
  Object.assign(w,{id,name:zh,localization:{zh:{name:zh},en:{name:en},ja:{name:ja}}});
  edit(w);
  write(file(id),w);
}
const nuclear = ['EF_RX_78GP02A_Bombing_Nuke','ZN_MS_06C_Bombing_Nuke'];
const nameOf = ref => ref.$resource?.split('/').at(-2) || ref.id;
function equip(unit,ids=[],primary=false) {
  const path='data/units/'+unit+'.json';
  const doc=read(path);
  const base=doc.variants[0];
  const inheritedMain=base.main_slots;
  const inheritedSub=base.secondary_slots;
  for(const v of doc.variants) {
    const kit=v.overrides??v;
    const weapons=kit.weapons??base.weapons;
    const main=(kit.main_slots??inheritedMain).filter(i=>!nuclear.includes(nameOf(weapons[i])));
    const secondary=(kit.secondary_slots??inheritedSub).filter(i=>!nuclear.includes(nameOf(weapons[i])));
    for(const id of ids) {
      let i=weapons.findIndex(g=>nameOf(g)===id);
      if(i<0) i=weapons.push({$resource:'res://'+file(id)})-1;
      if(!main.includes(i)&&!secondary.includes(i)) (primary && main.length<5?main:secondary).push(i);
    }
    if(main.length>5||secondary.length>5)throw Error('No free slot on '+unit);
    if(kit.main_slots||String(main)!==String(base.main_slots))kit.main_slots=main;
    if(kit.secondary_slots||String(secondary)!==String(base.secondary_slots))kit.secondary_slots=secondary;
    if(unit==='MS_09G') {
      const layer=kit.unit?.layers?.find(l=>l.name==='ZN_TwinHeatHawk_AF');
      if(layer) {
        delete layer.hidden;
        layer.equipmentOwners=ids;
        layer.visibleWhen={weaponDisplayIndex:1,heldWeapon:ids};
      }
    }
  }
  write(path,doc);
}
function single(w) {
  for(const key of ['volley','burst','simultaneousMounts'])delete w[key];
  w.pellets=1;
  w.fireMode='semi';
}
function utility(id,zh,en,ja,delivery,cooldown,icon='Mortar_1') {
  copy('Common_EyeFlash',id,zh,en,ja,w=>{
    single(w);
    delete w.clip;
    delete w.visualFx;
    delete w.parameters;
    w.delivery=delivery;
    w.slot='secondary';
    w.icon='res://assets/ui/weapon-icons/'+icon+'.png';
    w.displayIndex=0;
    w.requiredParts=[];
    w.tuning={...w.tuning,magazine:1,interval:cooldown,reload:cooldown,range:delivery.aimed?1300:delivery.radius,switchTime:0.35};
    w.ammoCapacity=1;
    w.damage=w.damagePerShot=delivery.damage??0;
    w.damageComponents={shell:w.damage};
    const dp=delivery.kind==='mine'?500:0;
    w.nativePayload={DpDamage:dp};
    w.damageProfile={direct:{dp,components:w.damageComponents}};
    w.muzzleEffects=[];
    w.muzzle={mounts:[{bone:'Body',offset:{x:0,y:0}}]};
    w.projectile={...w.projectile,spreadAngle:0};
  });
}
function rigRules(unit) {
  const path='data/units/'+unit+'.json';
  const doc=read(path);
  for(const entry of doc.variants) {
    const variant=entry.overrides??entry;
    for(const layer of variant.unit?.layers??[]) {
      if(['Eye','Eye_AimMode'].includes(layer.name)) {
        layer.visibleWhen={visorClosed:false,scopeActive:layer.name==='Eye_AimMode'};
        layer.requiredParts=['head'];
      }
      if(/^MSC_[LR]_2_[AB]$/.test(layer.name))layer.visibleWhen={podOpen:layer.name.endsWith('_B')};
      if(layer.name==='AnchorL_2'||layer.name==='AnchorR_2')layer.visibleWhen={[layer.name==='AnchorL_2'?'anchorLeftOut':'anchorRightOut']:false};
    }
    for(const ref of variant.weapons??[]) {
      if(nameOf(ref)==='EF_BeamSaber_Double_BBLDF' && ref.overrides?.combos) {
        const chain=ref.overrides.combos;
        if(chain.length===4 && chain[2].clip===chain[3].clip) {
          chain.pop();
          chain[2].strikes=2;
        }
      }
    }
  }
  write(path,doc);
}
export function installWristBursts() {
  const ids=new Set(['Common_ArmMG','EF_NT_1_ArmMG','EF_RX_78_NT_1_ArmMG','Common_ArmBR_Pink',
    'Common_ArmGL','Common_ArmGL_L','Common_ArmGrenadeLauncher']);
  for(const id of ids) patch(id,tuneWristBurst);
  // Older kit patches override the library (including 15 heat on the beam gun).
  // Keep the arm, muzzle, pose, damage and weapon-specific recovery.
  function clean(ref) {
    if(!ref || typeof ref!=='object') return;
    if(ref.$resource && ids.has(nameOf(ref)) && ref.overrides) {
      const p=ref.overrides;
      for(const k of ['fireMode','fireModeConfigured','ammoCapacity','reserveAmmo','volley'])delete p[k];
      for(const [key,fields] of [['heat',['perShot']],['tuning',['magazine']],['burst',['count','interval','schedule']]]) {
        if(!p[key])continue;
        for(const field of fields)delete p[key][field];
        if(!Object.keys(p[key]).length)delete p[key];
      }
      return;
    }
    for(const value of Object.values(ref))clean(value);
  }
  for(const name of fs.readdirSync('data/units')) {
    if(!name.endsWith('.json'))continue;
    const path='data/units/'+name;
    const raw=fs.readFileSync(path,'utf8');
    if(![...ids].some(id=>raw.includes(file(id))))continue;
    const doc=JSON.parse(raw);
    clean(doc);
    write(path,doc);
  }
}

export function installSpecialWeapons() {
  installWristBursts();
  for(const id of nuclear)patch(id,w=>{w.disabled=true;});
  equip('RX_78GP02A');
  // A lone count can also describe a sequence of frames or pulses.
  for(const id of fs.readdirSync('data/library/weapons')) {
    if(!fs.existsSync(file(id)))continue;
    const w=read(file(id)), n=w.nativePayload;
    if(w.importGroup!=='0079T2' && id!=='EF_RX_77_2_BR')continue;
    if(w.type!=='beam'||w.irradiation||!w.projectile||!(n?.ProjectileAttackTimes>1)||
      !(n.ProjectileAttackTimesDamageModifier>0 && n.ProjectileAttackTimesDamageModifier<=1))continue;
    w.penetrationCount??=n.ProjectileAttackTimes;
    w.penetrationFalloff??=n.ProjectileAttackTimesDamageModifier;
    write(file(id),w);
  }
  const texture=(unit,suffix)=>'res://assets/units/'+unit+'/textures/'+unit+'_'+suffix+'.png';
  for(const [unit,count,shots,interval] of [['MAN_08',5,40,0.13],['MAN_03',4,30,0.075],['MSN_02',2,50,0.075],['MSN_01',2,50,0.075],['MS_06Z',2,50,0.075]]) {
    const hands=count===2;
    const layers=hands?['ArmL','ArmR'].map(s=>unit==='MSN_02'?s:s+'_2'):count===4?['Funnel_1','Funnel_2','Funnel_3','Funnel_4']:[];
    const textures=(hands?['ArmL','ArmR'].map(s=>s+(unit==='MSN_02'?'_1':'_3')):count===4?['Funnel_1','Funnel_2','Funnel_3','Funnel_3']:['Funnel_1']).map(s=>texture(unit,s));
    for(const path of textures)if(!fs.existsSync(path.slice(6)))throw Error(path);
    patch('ZN_'+unit+(hands?'_HandFunnel':'_Funnel'),w=>{
      single(w);
      w.lockSeconds=1;
      w.delivery={kind:'bits',wired:unit!=='MAN_08',count,shots,interval,travel:0.72,radius:hands?170:235,layers,textures};
      w.heat.perShot=80;
      w.reserveAmmo=5;
      w.projectile.spreadAngle=0;
    });
  }
  // Keep the old save IDs. The non-nuclear load is called AMS in the project data.
  for(const special of [false,true])patch(special?'EF_GP_03D_MSL_ASP':'EF_GP_03D_MSL_AMS',w=>{
    single(w);
    delete w.disabled;
    w.tuning.magazine=w.ammoCapacity=w.projectile.container.count=1;
    w.projectile.container.deploySeconds=special?1.0:1.6;
    w.projectile.spreadAngle=0;
    w.delivery={kind:'pod',count:1,travel:w.projectile.container.deploySeconds,radius:special?580:1650,
      shots:special?3:24,interval:special?0.03:0.055,reverse:!special,spread:special?32:95,scale:2.6};
  });
  equip('RX_78GP03D',['EF_GP_03D_MSL_ASP'],true);
  for(const unit of ['RX_78GP03D','RGM_79SC','RGM_79SP2','RGM_79SP2_WD','RAG_79','RAG_79_G1','RX_81LA','RX_81LA_IMBA'])rigRules(unit);
  for(const id of ['EF_BeamLancer_Double_DF','EF_BeamSaber_Double_L_A_Fixed_AMX_002','EF_BeamSaber_E','EF_HeatDagger_E','ZN_MS_15B_BeamLance_B2','ZN_YMS_15_BeamSaber_B2','ZN_YMS_15_BeamSaber_B3'])patch(id,w=>{
    if(w.combos.every(c=>c.clip===w.combos[0].clip)){
      w.combos[0].strikes=Math.max(w.combos[0].strikes??1,w.combos.length);
      w.combos.length=1;
    }
  });
  for(const id of ['EF_RX_79_BD_ChestMS_Line','EF_RGM_79S_MS_Line'])patch(id,w=>{
    w.delivery={kind:'wire',turnRate:2.8};
    w.projectile.trackingSeconds=1;
    w.projectile.spreadAngle=0;
  });
  for(const left of [true,false])patch('EF_RAG_79_Anchor'+(left?'_L':''),w=>{
    const rod=read(file('ZN_MS_07B_HeatRod'));
    delete w.combos;
    w.template='tether_melee';
    w.tuning={...rod.tuning,windup:0.22,switchTime:0.4,returnTime:0.35};
    w.projectile=rod.projectile;
    w.projectile.texture=left?texture('RAG_79','AnchorL_2'):texture('RAG_79_G1','AnchorR_2');
    w.projectile.tether.mount.bone=left?'LeftArm':'RightArm';
    w.projectile.tether.layer=left?'AnchorL_2':'AnchorR_2';
    w.muzzle={mounts:[w.projectile.tether.mount]};
  });
  patch('ZN_MA_06_Leader',w=>{
    w.projectile.groundTarget=true;
    w.projectile.spreadAngle=0;
    w.tuning.range=1200;
    w.tuning.speed=1000;
    w.projectile.texture='res://assets/projectiles/Missile_3.png';
    w.warhead={kind:'electric',duration:4.9,radius:180,interval:1.2,stunSeconds:0.55,damage:300};
  });
  patch('Common_EyeFlash',w=>{
    w.delivery={kind:'flash',radius:150,stunSeconds:2,damage:0};
    w.tuning.range=150;
    w.damage=w.damagePerShot=w.damageComponents.shell=w.damageProfile.direct.components.shell=0;
    w.nativePayload.DpDamage=w.damageProfile.direct.dp=0;
  });
  for(const [id,seconds] of [['Common_Cqb_F_MSM_04N',1.5],['Common_Cqb_G_MSM_04N',2]])patch(id,w=>{w.statusStun=seconds;});
  patch('ZN_MA_08_Shock_A',w=>{
    w.delivery={kind:'shock',force:380};
    for(const s of w.combos)s.maxTargets=8;
  });
  for(const id of ['Common_Grenade_B_Burned','Common_Mortar_Bombing_Shell_Napalm','ZN_MS_10_MS_AMS'])patch(id,w=>{
    w.warhead={kind:'fire',duration:6,radius:Math.max(125,w.explosionRadius??0),interval:0.25,burnSeconds:3};
    w.statusBurn=3;
  });
  const barrage={kind:'barrage',duration:2.9,radius:155,interval:0.45,damage:350};
  for(const id of ['EF_PublicClass_AntiShipMS','EF_RX_78GP02A_MRLS_L','EF_RX_78GP02A_MRLS_L_L','ZN_4XMSL','ZN_AMX_002_AntiShipMS','ZN_MSM_03C_AMS','ZanzibarClassKai_0083_Turret_AMS'])patch(id,w=>{
    w.warhead={...barrage,radius:Math.max(155,w.explosionRadius??0)};
  });
  copy('Common_Cannon','Common_Cannon_AntiAir','弹幕加农炮','Barrage Cannon','弾幕キャノン',w=>{w.warhead=barrage;});
  copy('Common_DoubleCannon','Common_DoubleCannon_DiffusionArea_A','双联装弹幕加农炮','Twin Barrage Cannon','連装弾幕キャノン',w=>{w.warhead=barrage;});
  copy('EF_PublicClass_AntiShipMS','EF_PublicClass_BeamDiffusionMS','光束扰乱膜飞弹','Beam Dispersal Missile','ビーム撹乱幕ミサイル',w=>{
    single(w);
    w.tuning.magazine=1;
    w.tuning.reload=18;
    w.ammoCapacity=1;
    w.projectile.groundTarget=true;
    w.lockSeconds=0;
    w.category='other';
    w.projectile.spreadAngle=0;
    w.damage=w.damagePerShot=w.explosionDamage=w.explosionDp=w.explosionRadius=w.explosionInnerRadius=0;
    w.damageComponents=w.explosionDamageComponents={shell:0};
    w.nativePayload={DpDamage:0};
    w.damageProfile={direct:{dp:0,components:w.damageComponents}};
    w.warhead={kind:'diffusion',duration:15,radius:450,multiplier:0.5};
  });
  equip('PublicClass',['EF_PublicClass_BeamDiffusionMS'],true);
  utility('Common_MineLauncher_Continuous_Front_Space_YMS_15','连续布雷','Mine Dispenser','連続機雷散布',{kind:'mine',count:4,arming:0.9,spacing:105,proximity:80,radius:145,interval:0.12,duration:30,damage:4500},14,'Grenade_2');
  for(const id of ['YMS_15','YMS_15_MQVCustom','YMS_15E','MS_17R'])equip(id,['Common_MineLauncher_Continuous_Front_Space_YMS_15']);
  utility('Common_DemolitionChain_Back_Space_GP_03D','后方爆导索','Demolition Chain','爆導索',{kind:'chain',count:8,arming:1,spacing:90,radius:125,interval:0.1,duration:3,damage:3500},12,'Grenade_2');
  equip('RX_78GP03D',['Common_DemolitionChain_Back_Space_GP_03D']);
  utility('Common_DetectArea','区域侦测','Area Recon','エリア索敵',{kind:'scan',aimed:true,radius:650,duration:8},16);
  utility('Common_CameraGun','摄像枪','Camera Gun','カメラガン',{kind:'scan',aimed:true,radius:220,duration:12},10,'ShellSniperRifle_1');
  utility('SonarScan','声呐扫描','Sonar Scan','ソナー探知',{kind:'sonar',radius:1250,duration:6},12);
  equip('MSM_04N',['Common_CameraGun','SonarScan']);
  for(const id of ['RX_78GP00','RX_78SP'])equip(id,['Common_DetectArea']);
  for(const id of 'MSM_08 MAM_07 MSM_03C MSM_10 MSM_04G MSM_07S MSM_07_CharCustom MSM_07 MSM_07E RAG_79 RAG_79_G1'.split(' '))equip(id,['SonarScan']);
  copy('ZN_HeatHawk_AF','ZN_TwinHeatHawk_AF_A','双刃热能斧','Twin Heat Hawk','ツイン・ヒート・ホーク',w=>{
    for(const stage of [w,...w.combos,w.clashFinish])if(stage?.clip)stage.clip=stage.clip.split('__Armory_')[0];
    w.meleeEffects=[[],[]];
    for(const stage of w.combos){stage.swingEffects=[];stage.displayIndex=1;}
  });
  equip('MS_09G',['ZN_TwinHeatHawk_AF_A'],true);
}
