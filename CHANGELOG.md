## 0.1.69 - 2027-01-03

- Added the GM Light Armor with a beam gun or machine gun. The Prototype Kämpfer keeps its weapons and gains the Kämpfer’s stats and skills.
- Renamed Gundam [Ace] to Gundam [Full Equipment] and fixed its bazooka and hammer visibility. Efreet Custom gains dual heat swords DE.
- Shield stats now use shared presets. Red early standard shields have 8,000 HP at Lv.1 and 12,000 at Lv.2. Grenade B still explodes on impact and deals 75% of Grenade A’s damage.
- Added four music tracks and adjusted warning and impact sounds.

## 0.1.68 - 2027-01-02

- Blue Destiny units and the Pale Rider now draw twin beam sabers while their systems are active. The editor supports separate loadouts for each state.
- Adjusted melee damage, combos and lunges. EXAM and HADES increase ranged and melee damage, boost speed and recovery.
- Boost refills in 5 seconds after overheating or 7.5 seconds normally. Updated skill levels for evasion, tackle, forced injection and armor.
- Shoulder cannons can fire on the move. Adjusted heavy beam width and turning, and corrected FA78 missile launch positions.
- Added auto-lock, target priority and aim sensitivity settings. Swipe to select weapons on mobile. Health bars distinguish allies from enemies.
- Players appear above AI in battle rooms. Fixed a rejoin issue after disconnection and locked mobile play to landscape.

## 0.1.67 - 2027-01-02

- Fix AI units disappearing while their weapons, lights and shadows remain visible.
- Use individual unit rendering in battles with fewer than 48 participants. Larger battles use map-wide bounds for batched unit layers.

## 0.1.65 - 2027-01-01

- Move more AI, unit actions, weapon timing, projectile and objective updates into shared C# battle systems.
- Use Vulkan by default on Windows. Add more detailed battle timing and standalone simulation checks.
- Select the system language on first launch when a supported translation is available.

## 0.1.64 - 2027-01-01

- Separate fixed combat updates from display submissions and reuse unchanged unit layers, lights and shadows.
- Batch muzzle and hit effects and defer projectile art binding until drawing.
- Overlap large movement and collision batches with the next preparation work. Add simulation and rendering timing to the stress arena.

## 0.1.63 - 2027-01-01

- Run movement, unit state, AI commands and weapon updates through the shared C# battle simulation.
- Share baked skeletal poses, update turret bearings independently and batch unit layers, lighting, shadows and projectile trails.
- Fix damaged limb repairs after armor purge and use the original sortie form for destruction scoring. Improve hit handling after joining an ongoing battle.
- Replace the isolated crowd simulator with tests using the game battle path, including a 200-tank scenario and frame-time reports.

## 0.1.62 - 2026-12-31

- Reduce repeated movement, targeting, weapon, collision and visibility work during large battles. Batch thruster flames and melee trails.
- Reuse common snapshot data across recipients on hosts and relays while retaining per-player filtering.
- Add a separate C# simulation benchmark for up to 1,000 visible units. This experiment is excluded from the game build and leaves live room limits unchanged.

## 0.1.61 - 2026-12-31

- Organize rooms by mode, submode and variant. Add Breakthrough with sector capture, retreats and stage-specific deployment limits.
- Increase map scale outside New City by 25%.
- Add two free trainer slots per faction with independent repair timers.
- Reduce repeated combat HUD, pose, projectile, lighting and visibility work in crowded battles.

## 0.1.60 - 2026-12-29

- Fix non-host players reverting to their original form immediately after activating EXAM, HADES or a transformation.
- Realign muzzle flashes and shot origins on the Zudah and other units with shared weapons.
- Restore each grenade's configured range. Standard grenades reach 1500, while ammo boxes and mines remain capped at 600.

## 0.1.59 - 2026-12-28

- Preview the trajectory of thrown items. Grenade range varies by weapon. Mines and ammo boxes travel up to ten unit lengths. Ammo boxes open on landing and restore 25% of reserve ammunition on interaction.
- Update supply station art, field construction and repairs. Add training cargo and revise the strategic weapon's appearance and deployment over weak connections.
- Add armor purge and ejection for supported units. Purging armor preserves damage to parts, ammunition and heat for matching weapons.
- Update Gatling, sniper and railgun fire, projectiles and impacts. Set beam machine gun reserves to five full overheat cycles.
- Improve lobby and battle networking and update Minovsky field rendering.

## 0.1.58 - 2026-12-28

- Share tactical points and cooldowns across each team. Earn 10 TP per second, or 12.5 when behind. Bombardment costs 500 TP (30s cooldown), and a 60s Minovsky field costs 1,000 TP (180s cooldown).
- Request a strategic weapon beside a surviving allied HQ for 1,500 TP (180s cooldown). Hold primary fire for one second to arm it, followed by the original five-second countdown.
- Add SFS beacons and riding controls. Update high-output melee, wrist sabers, dual launchers, secondary missile guidance and the GM Sniper II beam gun. Increase missile lifetime by 25%. A destroyed arm no longer launches or consumes its scheduled bazooka rounds.
- Support alternate forms and weapon slot swaps in the unit editor. Update battle loading art, app icons and the Odessa tile map.
- Reduce relay server work with a precompiled catalog and improve synchronization over weak connections.

## 0.1.57 - 2026-12-28

- Give the Zaku II FZ a charged Heat Hawk in all three kits. The G3 rifle kit and the FZ use a 50% normal and 75% high-output boost lunge bonus. High-output sweeps extend the trail and hit radius by 20%.
- Scale partial releases to 1.5x opening damage and DP. Full releases deal 3x opening damage and 2x opening DP.
- Show unobstructed allies across the camera view even in Minovsky interference. Restore the death static and blackout around the three-second spectator handoff without changing redeployment timing.

## 0.1.56 - 2026-12-28

- Move the main lobby to `101.43.110.226:13450`. Show unobstructed enemies on screen even beyond sensor range, including inside Minovsky fields.
- Restore the G3's purple shield in both kits with 12,000 HP. Preserve native shields when converting imported units to editable loadouts. Equip the G3 rifle kit with its custom beam rifle and the bazooka kit with a BF beam javelin.
- Apply missing shield modifiers to 132 imported kits across 66 units. Shields reduce boost speed by 15 and turn speed by 5 unless a custom modifier is set.
- Expand the 0079 T2 roster for testing. Stagger ship turret fire, allow five secondary weapons, and update wrist weapon bursts, beam effects, special munitions and hover dust.

## 0.1.55 - 2026-12-27

- Enable fog of war by default in local and online rooms. Hosts can turn it off before a match.
- Share sight between teammates outside Minovsky interference. Show hidden units as fading silhouettes without names or health bars. Under interference, distant silhouettes turn white.
- Retain the defeated pilot's view for three seconds, then follow the spectated teammate's vision.

## 0.1.54 - 2026-12-27

- Improve busy battles, reduce input and snapshot traffic, and smooth remote motion under jitter. Keep local shot feedback responsive during host changes.
- Allow team selection for reinforcements, explain formation limits, and fix match re-entry, opening flyovers and melee clash recovery.
- Show radar sweeps and mortar defense ranges on the tactical map. Match overhead health bars to team colors. Award 50 points per 10,000 HP restored to allies.
- Improve heat rod and hammer reach and aim. Update energy polearm rendering, training unit lights, carrier launches and depot construction costs.

## 0.1.53 - 2026-12-26

- Start the final battle playlist when either side falls below 25% strength or the last quarter of a timed match begins. Randomize the first track and alternate the two tracks until results. Training retains the regular playlist.
- Expand the in-game release notes in Chinese, English and Japanese to cover lighting, seasonal maps, engineering, targeting and combat changes from 0.1.52.

## 0.1.52 - 2026-12-26

- Shorten missile guidance by 0.5 seconds after launch for units and turrets. Keep lock-on times unchanged.
- Show magazine and reserve ammunition, heat gauges and overheat warnings on the weapon wheel. Give the build wheel the same translucent design, with available resources, blueprint prices and hammer strikes.
- Add field construction, repairable base turrets, radar sweeps with Minovsky interference, supply depots and replacement parts. Update AI targeting, structure scoring and combat notifications.
- Add touch and gamepad weapon wheels and per-device auto-lock options. Adjust vertical aiming, scope recovery and secondary weapon fire-mode controls.
- Illuminate New City windows and neon signs, vary power and flicker by window in Abandoned City, and light base entrances and turret indicators. Passing units now occlude bright sources while receiving diffuse light.
- Add Christmas Eve and New Year variants of New City, update the map editor and map authoring tools, and exclude work-in-progress maps from release matches.
- Improve cover outlines and rubble, hammer throws, cannon trails, and flight and transformation restrictions after part destruction.

## 0.1.51 - 2026-12-25

- Add configurable track and tire marks, walking footprints and water wakes. Expose contact anchors and widths in the unit editor.
- Refine melee trails and their lighting during swings.
- Tune UC 0079 T1 WIP units and their weapons. Add Pale Rider Cavalry with two loadouts and HADES artwork while keeping all WIP units out of the playable roster.
- Test equipment bindings, weapon activation, transformations, stat increments and T1 procurement.

## 0.1.50 - 2026-12-25

- Separate mortar targeting and ready-strip timing from battle presentation. Clear queued steering input when a bot takes over.
- Add remappable gamepad recall on D-pad Down. Preserve older custom layouts and move orientation lock to the mobile tab.
- Simplify the save page and update English and Japanese text for room states, vehicle categories, targeting and controls.
- Extend regression coverage for live captures, withdrawal repairs, controller input and artillery targeting.

## 0.1.49 - 2026-12-25

- Join a match in progress by replacing a bot. Update room listings, mobile lock controls, beam lighting and map/chat access after death.
- Update city objectives, fortress outlines, defenses and ruins. Add carrier launches, orbital scenery and consistent ship scale.
- Split fixed-gun vehicles from turret vehicles. Use W/S for throttle and A/D for steering on keyboards, correct aircraft mobility and show Guntank exhausts.
- Keep the ready strip steady through reload and burst overlap. Apply scene lighting to mortar fire and center a compact targeting map on the shooter.
- Allow both teams to board unoccupied vehicles. Charge the launch team once, award combat credit separately and send withdrawn units to repair. Suppress pilot landing sounds.

## 0.1.48 - 2026-12-24

- Deploy two Early Type GMs with 90 mm machine guns for the Federation and two Zaku II Fs with 120 mm machine guns for Zeon as faction units.
- Slow fog drift by half and widen COST and respawn labels on compact unit cards. Show assignment without slot numbers.
- Set NT-1 beam rifle and bazooka kits to 1300 and 1250 COST. Set bazooka area shell damage to 2500 and keep the held weapon visible during wrist fire.
- Fix Zaku Cannon muzzle placement and facing during stationary fire. Draw mortar rounds and smoke above units and remove the gravity arc in space.
- Use a one-second cooldown after melee combos.

## 0.1.47 - 2026-12-24

- Match follow-up melee recovery to the opening strike and shorten the post-hit wait for weapon switching and firing by 25%. B and dual B swings now wind up in at most 0.14 seconds.

- Add snowy terrain, drifting fog and four weather choices on five ground maps. Start at a shared random time and cycle through a day in 20 minutes.
- Light up unit sensors, weapons and combat effects at night. Add LED mask editing and refine weapon readiness feedback.
- Share unobstructed radar contacts with teammates and retain their last known position for three seconds. Check sniper lead visibility and reduce AI sniper accuracy.

## 0.1.46 - 2026-12-24

- Outline both ends of split reticle arcs and share ammo and heat colors across weapon slots. Green shows remaining rounds or heat capacity, yellow shows reloading, and red marks exhaustion, overheating or damage.
- Use red below half progress, yellow from halfway, and green at completion for both charge and missile lock indicators.

## 0.1.45 - 2026-12-24

- Consolidate primary and secondary weapon readiness in the reticle. Magazine pips show approximate ammo, heat arcs show remaining headroom, and charge or missile guidance appears only when active.
- Reuse weapon presentation data, melee ribbon geometry and thruster trail slots. Reduce repeated AI, terrain and weapon lookups and skip empty precipitation pixels.
- Negotiate sparse UDP snapshots per connection, reusing acknowledged weapon definitions, staggering keyframes and keeping compressed data binary. Preserve legacy snapshot formats for older peers.
- Decode gameplay updates on an ordered guest worker and keep scene changes and gameplay authority on the main thread.

## 0.1.44 - 2026-12-24

- Show secondary and primary cooldowns, reloads and overheat recovery independently below the reticle, matching the left and right weapon cards.
- Keep a full inner circle for a single heat source. Split heat into left and right arcs only when both weapons use heat.
- Show each weapon's next-shot heat warning, including fully charged shots, and flag unavailable or empty weapons.

## 0.1.43 - 2026-12-24

- Replace the center sight, lock and charge symbols, and hit flash with scalable HUD art. Main and secondary weapon meters use opposite arcs when both are active.
- Keep weapon heat, reload and overheat feedback separate from the aiming aperture. Clear stale charge progress after switching slots.
- Avoid duplicate menu sound connections when a settings control changes tabs.

## 0.1.42 - 2026-12-24

- Cache skeletal poses and draw order, precompute blade bounds and reduce battle effects and weather filter work.
- Negotiate compact UDP snapshots and input packets per connection. Reuse confirmed states and repeated weapon data while keeping the legacy transport available.
- Start the map flyover on the lobby release signal and deliver the initial state reliably on a separate channel.
- Smooth steady remote movement with a bounded visual lead. Collision, hit tests and local movement keep their simulation positions.

## 0.1.41 - 2026-12-24

- Add Gundam NT-1 and Zaku II Kai. NT-1 fires a nine-round wrist burst from the left arm first. Losing an arm stops the burst.
- Store attack bonuses and percentage resistances in unit definitions so the editor, training and deployed units use the same values.
- Let tackles damage enemy headquarters and wrecks before they explode. Keep lateral boost movement from turning the upper body.
- Smooth elevation changes, adjust shallow and deep water, mark Odessa as a 3D work in progress and update hit feedback.
- Let players return from results individually. The room shows who is still reviewing results and waits for them before starting the next battle.

## 0.1.40 - 2026-12-24

- Add Abandoned City, Riverside City and Odessa Mining Base. Abandoned City and Riverside City roll clear skies, fog or rain once per battle, shared by all players.
- Show the battlefield, weather and team sizes before deployment. Refresh the lobby, tactical map, emergency return and boarding prompts.
- Add stepped terrain, shallow and deep water, elevation-aware aiming and an altimeter to training. Give submerged machines depth-dependent colors and moving highlights.
- Award capture points when a position changes hands and improve unit separation, boarding effects and menu responsiveness.

## 0.1.39 - 2026-12-23

- Start repairs and settle the deployed machine's full COST when its dismounted pilot is killed.
- Leave damaged hulls in the field for enemy pilots to capture. Synchronize ownership across respawns and avoid charging either team's gauge twice.
- Give infantry a single small rear thruster flame rendered beneath the pilot.

## 0.1.38 - 2026-12-23

- Equip dismounted pilots with thrusters and a shared weapon grip. Match machine-gun visuals to head vulcans.
- Add a short-range welding torch in slot 3. It repairs friendly units for 1,000 HP/s or deals 100 damage/s to enemies.
- Confirm weapon hits on the reticle after damage resolves. Ranged hits play a short cue and melee hits use the marker alone.
- Favor low and medium COST AI units, allowing at most one unit costing 400 or more per formation.
- Charge 125 thruster heat for dodges and tackles. Add 10 points to beam and ballistic attack bonuses and all percentage resistances on resolved units.

## 0.1.37 - 2026-12-23

- Add faction deployment cards, COST-based sortie budgets, capture credit for allies in the zone and settlement receipts.
- Refresh the two-team scoreboard, results and emergency return flow.
- Give mortars a configurable minimum range, turn before firing, use slower ballistic shells and leave a billowing smoke trail.
- Exclude airborne targets from grenade and mortar damage. Keep space flight mode limited to alternate armament.

## 0.1.36 - 2026-12-22

- Refresh menus, loadouts, research, contacts and the unit catalog with editable Godot scenes and a shared nine-slice theme.
- Add separate lobby and battle loading backgrounds, team loading rosters and a local progress bar. Wait for all connected human players before deployment.
- Update the relay and client together for live loading progress. Keep the existing protocol and the 60-second loading timeout.
- Refresh spectator controls, team gauges, score notifications, standings and tactical support cards.
- Align the Guncannon twin cannon and mortar launch positions with the barrels, including the first salvo.

## 0.1.35 - 2026-12-22

- Add synchronized component damage, detached parts and damage effects. Disabled weapons remain selectable and show a red icon.
- Increase existing unit durability by 9,000 and round newly imported durability to the nearest 500.
- Keep the Gouf Custom and Gouf Flight Type Gatling guns usable after shield loss, with damaged shield art, 900 damage and 50 DP per shot.
- Launch mortar shells from each barrel on a shallow arc and preserve landing warnings for distant defenders.
- Show formation restrictions over the unit preview without changing card size.
- Add the UC 0079 T1 research trees, reserved unit previews and faction procurement with ProjectGreed production prices.

## 0.1.34 - 2026-12-21

- Preserve millisecond precision for weapon timing and carry fractional cooldowns across combat ticks. Set the shield Gatling gun to 0.075 seconds per shot.
- Add missing non-WIP units to existing test hangars while preserving duplicate units, paint and formation slots.
- Give both Guntanks a single A strike and both Guncannon kits an A to F combo.
- Fire the first mortar round on target confirmation. Replenish ammunition every two seconds while supplying.
- Align the MS-06R-3S beam rifle with the ground rifle, adjust Guncannon charge damage and reduce sniper beam damage.
- Separate airborne and ground melee, improve aircraft visibility, increase flight boost speed and keep equipped beam sabers lit through hit reactions and death.

## 0.1.33 - 2026-12-21

- Add a live two-team scoreboard with independent scrolling and synchronized scores, kills, assists and deaths. Hold Tab to view it on PC. Secondary weapon cycling defaults to C.
- Add configurable keyboard, controller and touch layouts. Use the reticle position for target locking across all three input methods.
- Place weapon cards on either side of the durability gauge. Show system startup in the center and the active countdown on the skill icon.
- Set tackle and emergency evasion costs to 100 thruster points each. Full Boost lasts 15 seconds, halves normal boost consumption and increases recovery by 25%.
- Add pilot dismounting and boarding, outpost transport and deployment previews. Improve AI behavior around headquarters and supply zones.
- Update mobile suit loadouts, melee animations, muzzle positions and combat effects. Add kit renaming to the developer editor.

## 0.1.32 - 2026-12-20

- Extend pink beam sabers from the grip on equip. Preserve the original pixel art and painted colors as the blade flexes during a swing and straightens after it.
- Follow the curved blade with the slash trail and avoid full-length blade shadows during ignition. Melee reach, damage and network rules are unchanged.

## 0.1.31 - 2026-12-20

- Show remaining DP and thrust on the player ring. Keep both weapon cards visible and show overheat in red on the lower thruster gauge.
- Separate mobile aiming and firing, keep stick boost independent of evasion, and open the tactical map from the radar. Expand battle chat.
- Align the Efreet shotgun flash and boost ignition with the weapon and exhaust mounts. Refresh pink saber art, rifle impacts and heavy beam discharge.

## 0.1.30 - 2026-12-20

- Run multiplayer battles on the room host. Reduce relay bandwidth with acknowledged snapshot deltas, compact remote motion and projectile data, and adaptive update intervals under load.
- Refresh the maintenance roster and balances when claiming mission rewards. Preserve separate copies of the same unit and roll back failed claims.
- Correct muzzle parallax by up to 10 degrees per barrel, including turret weapons, charged beams and sustained flames. Preserve indirect fire and grenade trajectories.

## 0.1.29B - 2026-12-19

- Localize client menus, equipment, missions, paint tools, multiplayer messages and battle displays in English and Japanese. Search by translated names, original names or unit IDs.
- Restore the compact roster width and shorten the mastery bar while keeping the level and formation status visible.
- Ship Windows and Android clients for the existing 0.1.29 server. The network protocol stays at 10.

## 0.1.29 - 2026-12-19

- Default the desktop window to 1600 by 900. Prevent roll restarts during reconciliation and restore the guest airdrop after emergency return.
- Resolve weapon kits using the owning pilot's mastery before joining a battle. Select the second available main slot at deployment, falling back to the first. Restore enemy AI health, targeting and overhead indicators after redeployment.
- Show unready pilots in yellow. Display recent chat messages over the battlefield and support sending with Enter or the send button.
- Restore emergency evasion on all standard Ground Gundam kits. Remove grenades and use a nine-round chest gun salvo with the head vulcan cooldown on both Ground Gundam variants.
- Add R3 tackle, a dedicated melee impact flash and beam gun visuals for both MSM-03 chest emitters.
- Credit online task events to the correct pilot and show battle mode, faction and era requirements. Display sky-blue mastery progress on unit cards and in maintenance.

## 0.1.28 - 2026-12-19

- Correct the Magella and RFF-06 180 mm cannon muzzle points. Ordinary tackles now play a metal impact with a shockwave, sparks and local camera feedback.
- Add 50 boost speed points at launch and a further 25 with forced injection. Bazooka and cannon kits apply -15 boost and -30 turn speed. Include updated unit, tackle and holstered weapon definitions.
- Credit each eligible formation slot with 1000 mastery XP on victory or 500 on defeat. Levels 2–5 require 1000, 2000, 4000 and 8000 cumulative XP. Painting opens at level 5.
- Mark profiles as test saves. New profiles start with 50 hangar slots and every non-WIP unit.
- Recenter the touch reticle in front of the unit within 0.8 seconds of release, including sniper scopes.

## 0.1.27 - 2026-12-19

- Add instanced beam bolts, charge and impact effects, rocket exhaust and smoke, shield hits, melee trails, propulsion, stagger and environment-specific unit explosions.
- Cache fixed effect geometry, reject offscreen instances and skip transparent shader work. Reuse rocket trail styles, melee layer bindings and AI sensor ranges. See the [Windows measurements](docs/battle-effects-027.md).
- Reduce AI orbiting and account for inertia in space. Scale emergency evasion with boost speed.
- Adjust MS movement, boost and both turn rates by +5, +45 and +25 for each turn rate. Use shields and kit modifiers for equipment mobility. Correct the GM beam spray loadout and update weapon editing.
- Split each HQ's strength cost evenly between effective damage and destruction. Preserve contribution rewards.

## 0.1.26 - 2026-12-19

- Migrate the five custom WarKernel modules to C# for movement, pose solving, layer updates, projectile queries and trail rendering. Use Godot 4.7.2 .NET to build the client and server.
- Bake skeletal motion, batch sprite and shadow updates, and reuse map, combat audio and effect resources.
- Cache weapon schedules and AI weapon data, consolidate timer updates and pool projectile state while preserving the network snapshot format.
- Add battle regression tests and [Windows benchmark results](docs/battle-managed.md). Weapon updates are faster, but large battles still show frame-time regressions compared with the previous C++ modules.

## 0.1.25 - 2026-12-18

- Share compiled animation curves and bone transforms across units. Skip redundant pose and layer updates while keeping independent sprite animations and weapon mounts in sync.
- Reduce repeated work in movement, projectile checks, resupply, battle HUD updates and tactical map rendering.
- Move propulsion trail animation to the GPU and bound particle storage.
- Add a reproducible CPU benchmark for 50 and 100 units and regression coverage for animation sampling, equipment visibility and held poses.

## 0.1.24 - 2026-12-18

- Group duplicate weapon texture references in the paint editor while keeping held and stowed (NotUsing) layers independently editable.
- Preserve separate turret mounts and existing per-layer paint mappings. Undo restores each layer's previous colors.

## 0.1.23 - 2026-12-16

- Show paint and sale actions for the initial maintenance selection and retain hangar paint links across formations.
- Share layer paint resolution in local and multiplayer battles and preserve painted sprites when preparing the texture atlas.
- Revise the paint editor with separate body and equipment color groups, layer-specific overrides, palette slots and undoable replacements.
- Correct the RGM-79 arm and shoulder rig and cover the updated layout in the skeleton tests.

## 0.1.22 - 2026-12-14

- Manage named paint schemes from the paint editor and assign the selected scheme to each hangar unit, including linked formation slots.
- Separate unit and weapon colors in whole-unit editing, sort similar source colors together, and enlarge the saved palette panel.
- Apply selected paint in previews and combat, and synchronize named schemes between network players with protocol 10.
- Source release; no platform export or device performance claim.

## 0.1.21 - 2026-12-13

- Rebuild unit painting around unique source textures and original-color replacement maps, with live whole-unit preview, kit and terrain selection, rotation, zoom and per-part or whole-unit restore.
- Save compact paint mappings and synchronize them between players; apply saved paint to the offline player unit and migrate compatible legacy PNG schemes.
- Advance the lobby protocol to 9 for paint-map transfer. Source release; no platform export or device performance claim.

## 0.1.20 - 2026-12-13

- Add contact tasks, procurement prototype and warehouse inventory, including faction trust, prerequisite tasks, acceptance rewards and editable task conditions.
- Add unit mastery, sale confirmation and unit purchase-price authoring; refine maintenance, formation and compact roster cards.
- Show effective weapon-kit mobility penalties in the unit editor and synchronize unsaved shared-weapon changes with previews.
- Award capture progress and score to active allies inside the point when capture completes; expand task and UI regression checks.
- Source release; no platform export or device performance claim.

## 0.1.19 - 2026-12-12

- Reworked formation, maintenance and owned-unit cards, kit-based loadouts and developer authoring tools.
- Added the technology development page and standalone tree editor with prerequisite links, shared unit selection, WIP/era filters and imported or unit-based project icons.
- Unlock both UC0079 foundation technologies automatically without charging resources, including existing profiles.
- Added ProjectGreed-style currency icons, themed avatar selection, and a read-only encyclopedia with unit attributes and kit weapon details.
- Added era/adaptability filters, wider scrollbars and mouse/touch list dragging; preserved developer-only WIP visibility in formation selection.
- Includes the accumulated unit data, skeleton/editor, training and UI corrections since 0.1.18. Source release; no platform export or device performance claim.

## 0.1.18 - 2026-12-10

- Split AI into formation, objectives, orders, perception, navigation, threats, combat and special-tactics modules; remove contract-specific patrol and reinforcement AI.
- Add authority-owned move, hold, patrol and attack intents with priorities, expiry and recovery snapshots for future commander/map-script integration.
- Improve actual mortar firing, sniper scope/range, turret aiming, charged secondary fire, ballistic bombing, melee counters and broken-part weapon selection.
- Cache map objective drawing, cull orbital stars by chunk, cache weapon presentation and bake blade texture bounds; reduce distant pose submission frequency.
- Bound detailed shadows and use small centered circular ground shadows for simplified units. Batch dust/water wakes on the GPU and bound particle emission and occupied instance submission.
- Keep particle timestamps precise in OpenGL during long matches and clear expired ring slots without removing newer replacements.
- Document controlled desktop measurements and remaining dense-battle CPU spikes in [the optimization report](docs/optimization-2026-12-10.md). Continuous-boost premature overheating remains unconfirmed; no Android-device performance claim or export build is included.

## 0.1.17 - 2026-12-10

- Split unit runtime data into readable shared weapon, animation, audio and visual resources; align mobility authoring and remove imported metadata.
- Revise room formations, tactical maps, deployment markers, input aiming and compact combat HUD; lock the contract mode entry.
- Restore independent HQ durability, map combined HQ damage to half initial strength, and award cumulative damage and destruction contribution points.
- Keep Panzerfaust loaded art until emission and its empty tube held until weapon switching; redeploy with weapon 2.
- Reduce shadow rendering resolution and refresh rate, restore hover acceleration, attach melee effects to units, and remove artificial minimum boost-fill width.
- Continuous boost exhaustion at roughly 25 remaining is not reproduced in current tests; this report remains open.

## 0.1.16 — 2026-12-09

- 新增合作行动，房主可在简报中选择空降入口。随机战区包含四类目标、补给点、巡逻队与边缘增援。
- 行动中损失的机体永久消耗，完成任务后在撤离区按 F 等待五秒。系统技能改为 V。
- 迫击炮落点与重新部署地图准星跟随指针即时刷新。

## 0.1.11 — 2026-12-06

- 联网客户端以本机看到的目标位置判定投射物命中，将射击编号与命中结果交给房主或服务器结算；本机立即显示命中反馈。
- 权威端按射击和弹丸编号去重，避免重复伤害；已发出的命中报告不会因射手随后进入硬直而被丢弃。
- 保留格斗压制等需要双方同步的近战判定由权威端处理。

## 0.1.10 — 2026-12-06

- 修复紧急归投倒计时瞄准输入导致机身转向的问题；战术地图标记和选点准星现在显示在地图贴图上方，并移除多余的状态说明。
- 主要服务器地址更新为 `162.211.183.98:13450`；同步发布 Windows、Android 客户端及 Windows 服务端。

## 0.1.9 — 2026-12-06

- 联网协议升级为 4：按视野区块分发、附近角色 10 Hz 详细快照、全图标识 1 Hz；角色及嵌套状态差量编码，压缩放入工作线程，发送积压时跳过过时快照并保留关键战斗事件。客户端本机移动、动作和开火仍即时执行。
- 房主离线时交给在线、已测得 Ping 最低的玩家，恢复全局 AI、飞行中弹体、攻击序列和战斗状态；普通玩家离开不终止战斗，重连恢复原身份。房间编组同步、踢人、空编组/不合规编组准备校验一并修复。
- 服务端默认端口改为 13450；GUI 增加 RX/TX 和发送队列显示。服务端权威工作进程不创建地图/机体纹理、阴影、粒子和环境效果。
- 修复本机网络残影和重复枪口、部署前基地出场、首命属性恢复、部署地点与已选择据点不一致、硬直结束动作停滞和格斗压制重复动画。预定部署人数仅初期显示。
- 部署/战术地图分页全尺寸对齐；编组预览持握 2 号武器，修正换装预览状态与适应性标签，补紧急回避图标，收紧击杀记录间距；主要服务器可点击直连。
- 格斗压制 3 秒平局则互相弹开，胜者后续命中击退败者；宇宙手雷前移速度翻倍；友军主基地免疫攻击。
- 战力按较大队伍人数 × 5000；每个主基地耐久按较大队伍人数 × 10000。摧毁一个扣除该队初始战力 10%，全毁直接失败；被毁基地不再补给或出击。
- 战斗优化：机体分层精灵复用、建筑空间索引、局部更新寻路阻挡、保留有效 AI 路线、分地图选择跳点寻路、推进器绘制复用、静止/地面状态快路径及 Windows 原生移动内核 v019。
- Windows、Android 客户端与 Windows GUI 服务端同步发布。详细验证条件和性能限制见 [本轮报告](docs/optimization-2026-12-06.md)，并不保证 50v50 稳定达到 144 FPS。

## 0.1.8 — 2026-12-06

- 联网玩家由所属客户端即时模拟移动、推进、闪避、武器动作和弹药；上传状态与有序开火事件，房主／服务端统一计算 AI、命中、伤害、硬直、死亡、据点和结算。
- 普通快照不覆盖本机操作；远端位置插值并有限外推。部署编号、关键状态版本和事件去重阻止旧数据覆盖新部署或重复造成伤害；重连收到新基线后恢复。
- 房间玩家卡片的准备状态右侧显示服务器实测 RTT；Ping 更新不改变准备状态，房间广播合并为最多每秒一次。联网协议升级为 3，客户端与服务端源码需同步更新。
- 对照原项目补齐独立起步推进喷发，关闭粒子选项仍显示；无方向输入时推进沿机体朝向。
- 手机操作独立成可编辑场景：双阶段浮动移动／瞄准摇杆、武器卡片切换、可用技能按钮。保留桌面 HUD 布局。
- 聊天按钮移出击杀信息区域；击杀信息显示致命武器图标及双方队伍色玩家 ID。
- 本次仅源码验证和推送，不生成 BUILD。公网高延迟／丢包及 Android 实机体验未验证。

## 0.1.7 — 2026-12-06

- 菜单分页、战斗 HUD、设置、武器卡片和结算界面改为可在 Godot 编辑器直观编辑的场景组件，保留响应式布局。
- 死亡转场在全黑阶段提前切入队友观战；部署列表实时同步据点归属，联网出击使用地点 ID 校验。
- AI 优先从己方据点复活；主基地受击后的 15 秒内回防基地，无据点时随机从己方主基地出击。
- 修复迫击炮右键取消、死亡关闭和硬直中断；头部火神炮空弹后自动进行 1 秒装填。
- 切换狙击武器解除锁定；隐藏桌面端左侧 TAB、F、H 操作提示。
- AI 集火回避方向短时保持，硬直时中止推进，普通 AI 推进不再误判玩家双击回避；格斗命中距离缩短 5%，AI 格斗偏好和接敌距离略提高。
- 宇宙手雷缓慢前移且不弹跳；宇宙单位仅与建筑、基地等设施碰撞。
- 主要服务器地址设为 `211.161.227.165:13450`；同步客户端和服务端版本号。本轮仅推送源码，不 BUILD。

## 0.1.6 — 2026-12-06

- AI 推进加入最短持续时间、重启间隔及转向限速，避免反复启停误触紧急回避；决策频率降低 10%。
- AI 按地图适应性编组，有远程弹药时先射击接近，再在突进距离内切换格斗。
- 蓄力圈在 50% 变黄，100% 变红并显示实线；修复过热式武器备弹充足时被误判为空弹。
- 同步此前战斗 HUD、响应式分页、手柄输入、单位动画、推进回避、弹药过热、狙击与手雷修复。


## 0.1.2 — 2026-12-05

- 修正部署、死亡与观战流程、战斗 HUD、武器反馈、惯性硬直和弹药表现。
- 修正 AI 武器使用、加农炮与迫击炮行为、机体倒影及手持/背负装备显示。
- 推进器持续焰火采用程序特效；优化粒子批处理、机体图集、视野裁剪和地图缓存。
- 优化空间索引、AI 查询、武器更新、缓存容量及音频通道；Windows 增加可选原生运动内核，Android 保留脚本回退。
- 增加战斗回归、运动等价、资源释放与 50v50 性能验证。
- 50v50 在测试电脑的默认 D3D12 / 720p 基地视角平均约 213 FPS，前线长测约 120 FPS；尚未稳定达到 144 FPS。详细条件见 [优化报告](docs/optimization-2026-12-05.md)。

## 0.1.1

- 移植基础玩法、地图、菜单与战斗 UI、系统技能。
