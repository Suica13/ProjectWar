// Start / Mid / End are visibility slices of a single high-energy round.
const magnums = new Set(['ZN_MA_08_BeamCannon','EF_RX_78GP03D_BeamCannon','ZN_AMX_002_BeamCannon']);
const waistAngles = [5,-5,20,-20,45,-45,85,-85,120,-120,150,-150,175,-175];

function shortStream(w) {
  delete w.visualFx;
  delete w.volley;
  delete w.burst;
  w.beamColor = 'Yellow';
  w.shortBeam = {
    enabled:true, duration:0.20, ticks:3, angles:waistAngles,
    width:9, warningSeconds:0.36, turnRate:0
  };
  w.heat.perShot = 80;
  if (w.fullCharge?.heat) w.fullCharge.heat.perShot = 80;
}

// Select an editor preset once, at import. Keep native effect names for audio
// and artwork provenance. Continuous streams and blades have dedicated renderers.
export function applyWeaponFx(w) {
  if (w.type === 'melee') return; // Only the G3 kit equips the high-output AF variant.
  if (w.id === 'ZN_MA_08_AA_BeamCannon') return shortStream(w);
  if (magnums.has(w.id)) {
    delete w.irradiation;
    delete w.projectile.sequence;
    w.beamColor = 'Yellow';
    w.visualFx = {fire:'beam_magnum', shot:'beam_magnum', impact:'beam_magnum'};
    return;
  }
  if (!w.projectile || w.irradiation || w.flame || w.projectile.tether) return;
  const id = w.id;
  const category = w.category;
  const muzzle = w.muzzleEffects?.[0] || '';
  const preset = (shot, fire = shot, impact = shot) => {
    w.visualFx = {shot, fire, impact, ...w.visualFx};
  };
  if (w.type === 'beam') {
    const color = /_(Yellow|Blue|Green|Red|Pink)(?:\.png|_S)?$/.exec(w.projectile.texture)?.[1]
      || /_(Yellow|Blue|Green|Red|Pink)$/.exec(w.hitEffect)?.[1]
      || /_(Yellow|Blue|Green|Red|Pink)(?:_S)?$/.exec(muzzle)?.[1];
    if (color) w.beamColor ??= color;
    const blast = w.explosionRadius > 0 || w.hitEffect?.startsWith('Beam_Exp_') ||
      category === 'bazooka' || id === 'EF_HFA_78_3_MegaBeamCannon';
    const small = ['remote','machine_gun','beam_gun','beam_spray','beam_shotgun'].includes(category) ||
      /BMG|ArmBR/.test(id);
    if (blast) preset('beam_rocket');
    else if (category === 'sniper') preset('beam_sniper');
    else preset(small ? 'beam_gun' : 'beam_rifle', 'beam');
    return;
  }
  // Match only the gun because its auxiliary missiles share the same art.
  if (id === 'EF_Railgun_79_D_RG') return preset('railgun');
  switch (category) {
    case 'he_machine_gun':
    case 'machine_gun':
      preset('machine', /Vulcan/.test(id) || muzzle.endsWith('_S') || w.parameters?.kind === 'head_vulcan' ? 'small' : 'machine');
      break;
    case 'shell_shotgun': preset('machine'); break;
    case 'grenade': preset('grenade','none','cannon'); break;
    case 'mortar': preset('shell'); break;
    case 'cannon': preset(w.parameters?.kind === 'shoulder_cannon' ? 'shell' : 'cannon'); break;
    case 'grenade_launcher': preset('cannon','missile'); break;
    case 'sniper': preset('kinetic_sniper'); break;
    case 'bazooka': preset('rocket'); break;
    case 'missile': preset('missile'); break;
    case 'nuke': preset('missile','rocket','rocket'); break;
    case 'other':
      if (id === 'Common_ArmGL') preset('cannon','missile');
      else if (/Harpoon/.test(w.projectile.texture)) preset('cannon','missile');
      else if (['Common_EyeFlash','ZN_MA_06_Leader'].includes(id)) preset('machine','small');
      break;
  }
}
