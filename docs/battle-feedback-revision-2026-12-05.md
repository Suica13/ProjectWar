# Battle feedback revision - 2026-12-05

- Host starts without an extra ready gate; formation button always navigates to formation. Future clients (`room.is_host = false`) toggle readiness instead of starting the match.
- Initial selection countdown deploys automatically. Only the battle-start notice is displayed. Entry shields are updated during descent; landing ends entry immediately, including redeployment.
- HUD hides EN, DP and shield durability. Persistent secondary slot shows an empty state when unequipped. Vitals and weapon panels share dimensions and vertical placement. Feed is below the framed radar; abilities sit below the feed.
- Warning cutins above score presentation: yellow obstruction, shield loss and insufficient supply; red loss of balance and unit destruction.
- EN is no longer a gameplay cost. Existing heat mechanics remain. Ranged weapons use magazine and finite reserves (five times capacity); reload transfers available reserve ammunition. Base supply restores reserves. AI reloads and returns for supplies.
- Existing magazine sizes are preserved. Weapons without a capacity default to max(10, one burst count); `ammoCapacity` overrides this. Melee consumes no bullets. Empty magazines turn the card red and warn once on the next fire attempt, reset after reloading.
- `locksActions` is an explicit weapon bool, default true only for mortar equipment. Ordinary scheduled volleys do not immobilize the actor.
- Melee follow-ups require a new press; the original hit-end + 0.08 second transition window remains. Clash taps cannot restart weapon animations.
- Death retains velocity and brakes; stun retains inertial braking. Respawn clears old velocity. Beam trails last 0.34 seconds with a more saturated tint.
- Overhead display uses pilot name, HP and role badge. Radar camera follows each frame; actor markers sample at 1 Hz; sweep remains a continuous 2-second shader cycle. Terrain texture is shared and invalidated immediately on building destruction.

Verification: tools/verify.ps1 includes battle_feedback_revision (39 assertions). Native graphical captures: tests/capture_battle_feedback.gd. Shared-map graphical test: tests/map_render_revision.gd. Windows D3D12 was exercised; Android device interaction was not tested in this pass.
