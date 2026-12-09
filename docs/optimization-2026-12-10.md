# Rendering and AI optimization, 2026-12-10

This round follows release 0.1.17 and prepares 0.1.18. The initial release was committed and pushed as `40dc480`. No Android-device FPS result or export build is implied by this source release.

## Rendering changes

- HQ, capture and mission markers retain separate canvas commands. Only a changed marker redraws; an offscreen marker can be culled independently.
- Orbital stars retain their seeded positions and colors but are split into 1024-unit chunks. The solid map background remains below stars and terrain.
- Shadows retain the existing half-resolution mask and 30 Hz update budget. The player keeps a detailed shadow; at most 24 nearby units use detailed layered silhouettes. Other eligible units use a small, round, top-down shadow centered below the unit, with radius 21 world units. The simplified shadow has no oblique offset or model-size ellipse.
- Shadow caster eligibility, texture cells and source rectangles are cached until the model/texture/frame changes.
- Distant nonplayer poses submit at 30 Hz; near/player/clash presentation remains full rate. Authoritative movement, weapon timing and muzzle transforms keep their simulation timing. Beam blade trails can explicitly request the current pose.
- Weapon art/mount rules are resolved when the held weapon, attack presentation or layer visibility changes, instead of for every visible layer every rendered frame.
- Existing propulsion MultiMeshes submit the occupied instance prefix. Disabling particles while paused immediately hides retained instances. Environment particles use birth times and a bounded rotating emitter budget. Dust and water wakes use a retained 3000-instance GPU batch; the existing four-part stamp formulas run in its shader. Splashes and clouds retain their existing drawing path.
- Compatibility rendering packs MultiMesh custom data into half floats. Both wake and propulsion particle timestamps now use a two-second interval, with generation-checked CPU retirement of expired slots. This keeps late-match ages precise without resurrecting old particles at the interval boundary.
- Blade endpoints and colors for 302 existing texture frames are baked in `data/presentation/blade_bounds.json`; known blades avoid first-swing image readback. New or newer edited textures retain the existing fallback. Regenerate with `godot --headless --path . --script tools/bake_blade_bounds.gd` after changing authored weapon textures.

## AI changes

See [module and integration guide](ai-modules.md). Contract-specific pursuit, patrol-respawn and reinforcement-wave logic is removed; mode rules and the locked entry remain. All AI uses the generic modules and authority-owned order interface.

The new regressions exercise real mortar shell emission, HQ bombardment, sniper scope/spacing, broken weapon parts, secondary charge release, vehicle turret alignment, ballistic bombing with mixed armament, counters, order limits and attack-target fallback. Default tackle injection no longer gives unconfigured vehicles a mobile-suit tackle.

## Measurement method and limits

Windows desktop, Godot 4.7.2 Mono, D3D12 Mobile renderer, RTX 3060 Ti. Scripted tests disable VSync and frame caps. A 1920x1080 window may retain the project's 1280x720 world viewport; each report records both. Synthetic packed-unit views stress a different workload from ordinary map traversal. All numbers below must be tied to their actual scene, viewport and renderer.

The initial 0.1.17 100-actor benchmark recorded 8.44 ms mean frame time at spawn and 65.16 ms during an artificially packed contact phase. Early 0.1.18 tests reduced draw submissions but did not establish an across-the-board frame-time improvement. One early run overlapped regression work and is excluded from performance conclusions. A subsequent no-audio comparison changes workload and is diagnostic only. Neither is a valid claim of general FPS improvement.

Controlled comparisons (same scene, alternating full/detail-budget modes):

| Test | Reference | Optimized | Interpretation |
| --- | --- | --- | --- |
| 100-unit shadow CPU submission | 3.38 ms | 1.05 ms | About 69% less CPU time per mask rebuild |
| Shadow texture-layer submissions | 1286 | 389 | Detailed budget plus centered small circles |
| Static 100-unit view mean frame | 7.55 ms | 4.57 ms | Synthetic rendering comparison, not battle FPS |
| Orbital local-view primitives | 25,602 | 416 | Chunk culling avoids submitting offscreen star geometry |
| Orbital local-view mean frame | 1.16 ms | 0.32 ms | Bare seeded star scene, not the whole map |
| Water-wake scene, D3D12 mean frame | 5.30 ms | 0.71 ms | Alternating CPU/GPU drawing of bounded wake populations |
| Water-wake scene, OpenGL mean frame | 5.46 ms | 0.85 ms | Same particle-only comparison on the compatibility renderer |

Shadow draw calls were 623 versus 630: fewer layer submissions do not imply fewer GPU batches when the small-circle texture changes batching. The measured CPU saving is the relevant result. Reports: `artifacts/verification/shadow-cost-018.json` and `map-chunk-cost-018.json`.

The final isolated 100-actor run recorded 4.57 ms mean frame time at spawn and 36.96 ms during packed contact (contact p95 147.33 ms). The observer fixture was corrected during this round, and combat schedules are not identical to the original baseline; these values describe the final workload rather than prove an exact whole-battle speedup. Dense contact still has substantial CPU spikes.

Wake batching retains 3000 possible stamps and does not lower the draw-call count in this fixture (21 in both paths). It removes per-frame GDScript construction of the individual stamps. The batch can submit more primitives than the previous painter; expired and unused stamps collapse in the shader. This is a desktop CPU-saving result, not a mobile GPU guarantee.

An audit found that the inherited soak fixture changed only the room's map name without loading that map. The first complete 15-minute run and partial second run therefore validate repeated New City sessions, not multiple maps; their map labels must not be used as cross-map evidence. Node count returned to 73 after teardown, but the cross-map claim is withdrawn. The fixture now calls `select_map`, asserts the loaded ID, and records `loaded_map` separately. The corrected D3D12 run, before the final particle timestamp hardening, completed all eight 150-second sessions (20 minutes): four actual maps at 100 actors, followed by the same four at 36 actors. All `loaded_map` values matched the requested map; all teardowns returned to 73 nodes. Retained memory varied from 394.7 to 407.8 MB and ended at 403.7 MB; this includes resource caches and is not proof of zero memory leakage.

The final code also completed four 180-second sessions (12 minutes) across the actual four maps with 100 actors, OpenGL Compatibility and Windows native movement disabled. All reports record `native_movement: false`; all four teardowns returned to 73 nodes. Retained memory ranged from 383.3 to 390.8 MB and ended at 388.3 MB. This validates desktop script fallback and compatibility rendering, not Android-device performance. The earlier compatibility run was stopped to apply the timestamp fix and is excluded from final-code evidence.

Final functional checks: the earlier 21-suite pass remains valid for unchanged paths; eight affected suites were rerun after the final particle and AI changes, all passing. These include 4,805 native/script movement parity checks, 39 network-state checks, 57 unit-presentation checks, and actual compressed authority recovery of AI orders. The graphical rendering-budget suite passes 15 checks, including expiry across clock wrap and same-tick ring replacement.

Frozen CPU/GPU wake comparisons include dust, submerged bubbles and asymmetric surface arcs at two rotations and four ages. At simulated time 600.025 seconds, relative visible-signal error is 0.16% in D3D12 and 1.32% in OpenGL; no D3D12 pixel and seven OpenGL pixels differ by more than 0.04 in a color channel. This is a bounded rasterization comparison, not a claim of identical output on every GPU.

The full actor-tick continuous-boost test passed 92 checks across the 23 non-WIP entries on both native and script movement paths. It crossed the final 25 fuel units continuously before exhaustion. This does not reproduce or conclusively close the user's device/session-specific premature-overheat report.

## Primary references

- [Godot MultiMesh performance guidance](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html): batching and the limitation that a MultiMesh is culled as one object.
- [Godot SubViewport update modes](https://docs.godotengine.org/en/stable/classes/class_subviewport.html): one-shot rendering for cached or throttled offscreen targets.
- [Godot MultiMesh API](https://docs.godotengine.org/en/stable/classes/class_multimesh.html): visible instance limits and retained instance data.

- [Godot Compatibility canvas source](https://github.com/godotengine/godot/blob/master/drivers/gles3/shaders/canvas.glsl): instance custom-data unpacking uses half floats; short timestamps and explicit retirement avoid growing age error.
- [Godot shader color sampling](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shading_language.html#using-source-color): color texture hints across rendering backends.

No external plugin was required. Existing engine facilities were sufficient for these changes.
