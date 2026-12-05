# Cannon, AI weapon selection and particle rendering - 2026-12-05

## Behavior

Ordinary ground-target cannon shells no longer inherit the generic 100-unit sine arc. Grenades retain their own arc and air bombs retain their gravity rule. Mortars keep their ground destination fixed, descend at 700 world units/second, and point downward independently of the shooter's facing.

AI weapon ranking no longer penalizes its newly selected weapon for its own switch cooldown. A 20% current-weapon preference and a minimum commitment window cover switching, charging and lock acquisition. Depleted, reloading or overheated equipment may still be replaced. The focused ten-second test fires 19 shots with one switch, then confirms switching away from a depleted weapon.

## Rendering

- Propulsion trails and ignition/landing sparks share one bounded MultiMesh batch and a cached soft-edge texture. No invisible trail emission when particles are disabled.
- Ground dust uses cached layered-opacity stamps instead of per-frame antialiased circles.
- Water bubbles and foam arcs use a shared cached texture atlas.
- Blade ribbons use one indexed mesh and a fragment shader for continuous cross-blade alpha, replacing 12 separately submitted bands per segment.
- Existing particle count limits, lifetimes, positions and water/space tint multipliers are retained.

## Measurement

Windows, Godot 4.7.2 Mobile renderer / D3D12, RTX 3060 Ti, 1280x720, VSync disabled. Fixture renders 100 visible units, 500 propulsion trail records and 750 environment wake records; collision and AI simulation are excluded. 60 warmup frames, 180 measured frames per condition.

| Condition | Mean frame ms | P95 frame ms | Mean draw calls |
| --- | ---: | ---: | ---: |
| Before, particles off | 5.903 | 9.348 | 2032 |
| Before, particles on | 245.130 | 280.994 | 8036.867 |
| After, particles off | 5.022 | 6.010 | 2032 |
| After, particles on | 16.162 | 21.763 | 2034 |
| After, underwater particles on | 13.948 | 17.898 | 2034 |

These are controlled desktop rendering measurements, not Android results or full-match FPS. Reproduce with `tests/particle_profile.gd`; pass `-- wet wet` for the underwater fixture. JSON evidence is under ignored artifacts/verification/particle-profile-*.json.

Full verification suite passed. Additional actual mortar tests verify fixed X, downward orientation and descent per physics step. `tests/capture_blade_batch.gd` verifies a nonempty rendered ribbon surface and captures the native graphical result.
