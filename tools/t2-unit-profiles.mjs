// First playable pass. Final panel values (after the common import bonuses).
// Keep same-chassis variants together unless the armour, thrusters or role differ.
// The existing editor's data/authored files have precedence at runtime.
import assert from 'node:assert/strict';
import {boostRecovery} from './unit-combat-stats.mjs';

const designs = new Map();
function chassis(ids, walk, boost, turn, fuel, skills = '') {
  for (const id of ids.split(' ')) {
    assert(!designs.has(id),id);
    designs.set(id,{walk,boost,turn,fuel,skills});
  }
}
const passive = {
  E:'emergency_evasion', I:'forced_injection', A:'assault_armor', C:'melee_combo_control'
};
// F2, Fs, high mobility Zaku, Zudah and the experimental psycommu line.
chassis('MS_06F2_EFSF',65,150,175,130,'E');
chassis('MS_06FZ_Commander',70,190,210,145,'EI');
chassis('MS_06F_Sniper',60,145,165,125);
chassis('MS_06R_2',70,185,215,150,'EI');
chassis('MS_06R_2_JonCustom MS_06R_2_MsgCustom',70,205,225,160,'EI');
chassis('MS_06Z',65,180,205,150,'E');
chassis('MSN_01',75,205,250,165,'EI');
chassis('MSN_02',85,235,275,185,'AI');
chassis('MSN_02_Head',70,195,225,125);
chassis('MS_21C',75,185,175,130,'A');
chassis('EMS_10F',75,220,260,165,'AI');
// Dom / Rick Dom, preserving ground hover on the appropriate forms.
chassis('MS_09F MS_09F_BR',65,190,205,160,'A');
chassis('MS_09F_TROP',65,190,200,160,'A');
chassis('MS_09F_TROP_0083 MS_09G',70,200,220,170,'AI');
chassis('MS_09R2',65,180,165,160,'A');
chassis('MS_09S',70,205,200,170,'AI');
chassis('MS_09_K_1 MS_09_K_2',65,170,170,145,'A');
chassis('YMS_09J',70,195,210,160,'AC');
chassis('YMS_16M',60,160,150,150,'A');
// Gelgoog and Gyan lines.
chassis('MS_14A MS_14A_TB',70,185,220,150,'E');
chassis('MS_14B',70,205,225,165,'EI');
chassis('MS_14B_JonCustom',75,220,250,175,'EI');
chassis('MS_14C',65,170,190,145,'A');
chassis('MS_14F MS_14G_VD',70,195,230,155,'EA');
chassis('MS_14FS MS_14S_CharCustom',75,210,260,165,'EIA');
chassis('MS_14G',70,190,230,150);
chassis('MS_14JG MS_14JG_MsgCustom',75,210,260,165,'I');
chassis('MS_14S',70,195,240,155,'EI');
chassis('MS_15A YMS_15',75,195,240,155,'EAC');
chassis('MS_15B MS_15FS YMS_15E',75,215,260,165,'EIAC');
chassis('MS_15C',70,180,215,145,'A');
chassis('MS_15F',75,205,250,160,'EAC');
chassis('MS_15Kg YMS_15_MQVCustom',80,225,275,175,'EIAC');
chassis('MS_17',70,195,230,155,'EI');
chassis('MS_17R',75,215,250,165,'EIA');
chassis('MS_18E',75,220,240,175,'EIA');
chassis('YMS_18',75,220,240,175,'EIA');
// Amphibious MS.
chassis('MSM_03C',65,170,195,140,'AC');
chassis('MSM_04G',55,145,160,125,'A');
chassis('MSM_04N',65,155,175,140,'AC');
chassis('MSM_07',65,165,190,140,'E');
chassis('MSM_07S',70,180,210,145,'E');
chassis('MSM_07E',75,195,230,155,'EI');
chassis('MSM_07_CharCustom MSM_08',75,190,225,155,'EAC');
chassis('MSM_10',55,145,165,125,'A');
chassis('RAG_79',65,155,180,135,'E');
chassis('RAG_79_G1',70,175,200,145,'E');
// GM, GM Cannon and Guncannon branches.
chassis('RGC_80 RGC_80_TB RGC_80_WD',60,140,155,125);
chassis('RGC_80S',65,150,170,130);
chassis('RGC_83',65,160,180,140,'A');
chassis('RX_77D RX_77D_WD',65,150,170,130);
chassis('RX_77_4',70,170,190,145,'A');
chassis('RGM_79C RGM_79C_G__TB RGM_79C_Space',70,165,210,135,'E');
chassis('RGM_79D',70,165,210,140,'E');
chassis('RGM_79_D',65,155,175,135,'E');
chassis('RGM_79FD',70,195,225,155,'A');
chassis('RGM_79FP',75,185,220,150,'AC');
chassis('RGM_79G',70,175,225,140,'E');
chassis('RGM_79G_Space',70,175,225,140);
chassis('RGM_79L',80,210,275,130,'EI');
chassis('RGM_79GL RGM_79LV',75,195,250,155,'AI');
chassis('RGM_79HC',70,170,210,145,'A');
chassis('RGM_79N',75,200,255,160,'EI');
chassis('RGM_79Powered',75,205,240,165,'EI');
chassis('RGM_79S',75,200,260,160,'EI');
chassis('RGM_79SC',65,150,175,125);
chassis('RGM_79SP2',70,175,215,140);
chassis('RGM_79SP2_WD',70,185,230,150,'EA');
chassis('RGM_79V',70,180,220,145,'AI');
// RX and full-armour derivatives.
chassis('FA_78_1 FA_78_1B FA_78_G FA_78NT_1',65,175,195,150,'A');
chassis('FA_78_1_NA',70,195,225,150,'EI');
chassis('FA_78_2 FA_78_3',70,190,225,160,'A');
chassis('RX_78_3',75,205,255,160,'EIA');
chassis('RX_78_4_Bst',75,215,260,170,'EI');
chassis('RX_78_5_Bst',75,215,260,170,'EIA');
chassis('RX_78_6',70,190,205,155,'A');
chassis('RX_78_7 RX_78SP',75,210,260,165,'EI');
chassis('RX_78NT_1_FA',70,195,225,165,'A');
chassis('RX_80PR_2_HADES',70,200,250,155,'E');
chassis('RX_80PR_SpaceType RX_80PR_SpaceType_HADES',75,210,250,160,'EI');
chassis('RX_81 RX_81ST',70,200,245,155,'EI');
chassis('RX_81AS',75,195,240,155,'EAC');
chassis('RX_81FC',70,185,200,150,'A');
chassis('RX_81LA RX_81LA_IMBA',80,215,270,165,'EIA');
chassis('RX_78GP00',75,215,240,170,'I');
chassis('RX_78GP01',80,240,325,185,'EI');
chassis('RX_78GP01_Aqua',65,180,225,150,'E');
chassis('RX_78GP01_FB',85,265,365,200,'EI');
chassis('RX_78GP02A',70,220,265,180,'AIC');
chassis('RX_78GP03S',80,245,325,190,'EI');
chassis('RX_78GP04G',85,255,350,195,'I');
chassis('AGX_04',85,265,365,200,'EIA');

// Vehicles use the MOD's own controller speeds and cannot use MS passives.
const vehicleFuel = {RB_79_LateType:110,MAM_07:140,MAN_03:155,MAN_08:175,MA_05:165,MA_06:175,
  MA_08:200, MA_08_DZL:210, RX_78GP03D:220, AMX_002:220, HFA_78_3_SUPPLY:150};
const pricingSiblings = {FA_78_1_NA:'FA_78_1', HFA_78_3_SUPPLY:'FA_78_3', MSN_02_Head:'MSN_02',
  RX_80PR_2_HADES:'RX_80PR_2', RX_80PR_SpaceType_HADES:'RX_80PR_SpaceType', RX_81LA_IMBA:'RX_81LA'};
export function priceSibling(id) { return pricingSiblings[id]; }

// Standalone HADES artwork is also inspectable in the editor. Its old RTS
// combat stats must not turn into extra bonuses on a subsequent import.
export function inheritSystemStats(form, base) {
  for (const key of ['stats','attackBonuses','defenses','shield','mobility','boostCapacity',
                     'duel','equipmentBoostSpeedPenalty','equipmentTurnSpeedPenalty']) {
    if (key in base) form[key] = structuredClone(base[key]);
    else delete form[key];
  }
}

export function applyShieldMobility(shield) {
  if (!(shield?.hp>0)) return;
  shield.boostSpeedPenalty ??= -15;
  shield.turnSpeedPenalty ??= -5;
}

export function tuneChassis(u, abilities, vehicle) {
  applyShieldMobility(u.shield);
  // T1 flat reduction is half of the RTS value too. Percentage conversion
  // and the flat ten percentage points are handled by importedCombatStats.
  for (const defense of Object.values(u.defenses)) defense.flat = (defense.flat || 0)/2;
  if (abilities.has('tackle') && /^(RX_7[78]|RX_8[01]|FA_78|MS_18E|MS_14S_CharCustom|MS_15Kg)/.test(u.id))
    u.tackleGrade=2;
  const spec = designs.get(u.id);
  assert(spec || vehicle!=='mech'||vehicleFuel[u.id], 'Missing T2 chassis '+u.id);
  u.boostCapacity = spec?.fuel ?? vehicleFuel[u.id] ?? (vehicle==='ship' ? 200 : 150);
  Object.assign(u.duel, boostRecovery(u.boostCapacity));
  if (!spec) return;
  const m = u.mobility;
  Object.assign(m,{moveSpeed:spec.walk,boostSpeed:spec.boost,moveRotateSpeed:spec.turn,
    boostRotateSpeed:spec.turn,units:'mod_panel'});
  for (const key of spec.skills) abilities.add(passive[key]);
  if (abilities.has('HADES')) abilities.delete('Common_FullBoost');
  if (u.id==='MS_06F2_EFSF') u.stats.cost = 300;
  if (u.id==='MS_06F_Sniper') u.combatRole = 'support';
  if (u.combatRole==='normal') u.combatRole = 'general';
  const shield = u.layers.find(l=>l.name==='Shield' && !l.hidden);
  if (u.shield?.hp>0 && shield) {
    const key = shield.texture.replace(/\.png$/,'');
    const hp = u.id==='RX_78_3' ? 12000
      : /^EF_(EarlyStandardTypeShield|LaterStandardTypeShield)/.test(key) ? 8000
      : key.startsWith('EF_LaterTypeShield') ? 10000
      : key.startsWith('EF_GroundTypeShield') ? 5000 : 0;
    if (hp) u.shield.hp=hp;
  }
  if (!u.shield?.hp) m.shield={shieldMoveSpeedPerBuff:1,shieldBoostSpeedPerBuff:1};
}

export function kitTuning(u,kit,weapons) {
  const gmRifle = weapons.some(w=>w.id==='EF_GMRifle');
  if (gmRifle) {
    kit.name='吉姆步枪套件';
    kit.localization={zh:{name:kit.name},en:{name:'GM Rifle Kit'},ja:{name:'ジム・ライフル装備'}};
  }
  if (u.id==='MS_06F2_EFSF' && weapons.some(w=>w.id==='ZN_120mmMG_AntiAir')) {
    kit.name='120mm对空机枪套件';
    kit.localization={zh:{name:kit.name},en:{name:'120mm AA Machine Gun Kit'},ja:{name:'120mm対空マシンガン装備'}};
  }
  const name = kit.name || '';
  const bazooka = /火箭筒|火箭炮|巴祖卡|bazooka/i.test(name+' '+kit.id);
  const heavy = bazooka || /加农炮|加农砲|cannon/i.test(name+' '+kit.id);
  let cost = Math.max(0,Math.round((kit.cost||0)/25)*25);
  if (u.id==='RGC_80') cost = kit.id==='beam_spray'?50:0;
  else if (bazooka && !weapons.some(w=>w.type==='beam' && w.category==='bazooka')) cost=25;
  else if (gmRifle || /机枪套件|机炮套件/.test(name)) cost=0;
  else if (/光束喷枪|光束步枪|加农炮|狙击步枪/.test(name)) cost=50;
  return {cost,boostSpeedDelta:heavy?-15:0,turnSpeedDelta:heavy?-30:0};
}
