import fs from 'node:fs';
import path from 'node:path';

// Only inspect the projectile spawned by the firing turret and the actions
// downstream of Trigger. Charge flares and normal mega cannon rounds can use
// the same sprite. Neither determines whether the gun emits a stream.
export function readStream(mod, id) {
  const stem = path.join(mod,'Units/BattleUnits/Weapon/Beam',id);
  const file = [stem+'.gw',stem].find(f=>fs.existsSync(f));
  if (!file) return null;
  const raw = fs.readFileSync(file,'utf8').replaceAll('\r','');
  const payload = raw.split('[projectile_'+id+'_Projectile]')[1]?.split('\n[')[0];
  const trigger = raw.split('Action_'+id+'_Trigger]')[1] ?? raw.split('[action_'+id+'_Trigger]')[1];
  const unit = payload?.match(/spawnUnit:\s*"""\s*(Projectile_\w+)\*/)?.[1];
  const speed = Number(payload?.match(/\|ProjectileSpeed:\s*([\d.]+)/)?.[1]);
  const aim = trigger?.match(/^fireTurretXAtGround_withTarget:self\.getOffsetRelative\((.*)\)/m);
  if (!unit || !speed || !aim || !trigger.includes('fireTurretXAtGround:'+id)) return null;
  // A normal beam cannon can have the same aiming command. Require
  // repeated discharge steps and the actual attached beam effect.
  const repeats = trigger.split(id+'_Fire_Step_2,').length-1;
  const column = repeats>1 && raw.includes('attachments_addNewUnits:HighMegaCannon_1_EffectUnit');
  const fast = repeats>1 && raw.includes('attachments_addNewUnits:HighBeamRifle_1_Fast_EffectUnit');
  const mega = unit.includes('MegaBeamCannon') && column;
  const color = unit.match(/_(Blue|Yellow|Pink|Green|Red)(?:_|$)/)?.[1];
  const clip = trigger.match(/Play(Common_Shoot_\w+?)_Step_1/)?.[1];
  return {unit,speed,mega,fast,color,clip,sweep:aim[1].includes('x=select')};
}

export function configureStream(w, mod) {
  const src = readStream(mod,w.id);
  // This Greed-only kit has no 0079 weapon file. Keep its fixed burst.
  if (!src && w.id==='EF_HFA_78_3_MegaBeamCannon_BurstMode') {
    Object.assign(w.irradiation,{width:87,turnRate:0,warningSeconds:0.55});
    w.tuning.speed=1500;
    return;
  }
  if (!src) throw new Error('Missing irradiation payload or firing Trigger for '+w.id);
  const spec = w.irradiation;
  const heavy = /^ZN_(Apsaras|AMX_002|MA_08)/.test(w.id);
  spec.projectileUnit = src.unit;
  spec.animation = src.mega ? 'HighMegaCannon' : src.fast ? 'HighBeamRifle_Fast' : 'BeamCannon';
  spec.width = src.mega ? (heavy ? (w.id.includes('ApsarasIII')?156:132) : 81) : 34;
  spec.warningSeconds = heavy ? 0.75 : src.mega ? 0.55 : 0.4;
  spec.turnRate = !src.sweep ? 0 : !src.mega ? 26 : ({
    EF_RX_78_4_HighMegaLauncher:17.5,EF_Burstliner_BeamCannon:15,
    ZN_AMX_002_MegaBeamCannon:14,ZN_MA_08_MegaBeamCannon:14})[w.id] ?? 13;
  if (src.mega && src.sweep) spec.turnRampSeconds = 0.3;
  else delete spec.turnRampSeconds;
  w.beamColor = src.color || w.beamColor;
  w.clip = src.clip || null;
  w.tuning.speed = Math.max(900,src.speed*12);
}
