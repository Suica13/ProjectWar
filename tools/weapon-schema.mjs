// Legacy imported distances were stored in sprite-local units.
export const LEGACY_DISTANCE_TO_WORLD=2.6;
const COORDINATE_ZERO_TOLERANCE=0.000000001;
export function clearWeaponPenalties(w){
 delete w.boostSpeedPenalty;
 delete w.turnSpeedPenalty;
}
export function cleanWeapon(w){
 if(!w?.id||(!w.tuning&&!w.nativePayload))return w;
 clearWeaponPenalties(w);
 for(const key of ['min','max','en','hitsPerShot','changeHeldWeapon','presentationFamily','editorOverrides'])delete w[key];
 if(w.parameters){
  const keep=new Set(['kind']);
  if(w.type==='beam')for(const k of ['heat','recovery','overheatedRecovery'])keep.add(k);
  if(w.chargeSeconds>0)for(const k of ['damage2','speed2','heat2'])keep.add(k);
  w.parameters=Object.fromEntries(Object.entries(w.parameters).filter(([k])=>keep.has(k)));
  if(!Object.keys(w.parameters).length)delete w.parameters;
 }
 const n=w.nativePayload;
 if(n&&('ProjectileExplosionRange' in n||'ProjectileBlastRange' in n)){
  const inner=(n.ProjectileExplosionRange||0)*LEGACY_DISTANCE_TO_WORLD;
  w.explosionRadius??=Math.max(n.ProjectileExplosionRange||0,n.ProjectileBlastRange||0)*LEGACY_DISTANCE_TO_WORLD;
  w.explosionInnerRadius??=('explosionEdgeMultiplier' in w?0:inner);
  delete n.ProjectileExplosionRange;delete n.ProjectileBlastRange;
 }
 // Numerical residue from a 90-degree rotation, not an authored offset.
 for(const mount of w.muzzle?.mounts||[w.muzzle])if(mount?.point)for(const key of ['x','y'])if(Math.abs(mount.point[key])<COORDINATE_ZERO_TOLERANCE)mount.point[key]=0;
 return w;
}
