# Optional Windows movement kernel

`war_kernel.gdextension` supplies only the high-frequency movement calculation. Godot `CharacterBody2D.move_and_slide()` remains responsible for collision. Health, weapons, AI, networking intentions and authoritative 60 Hz simulation remain in the Godot components. All calls stay on the main physics thread.

Windows x86_64 uses the included release DLL. Android excludes `native/*` from its export and uses `unit_motor.gd::step_script()`. Missing extensions also fall back to that script. `--script-motor` forces the fallback for A/B testing. Runtime hot reload is disabled: close **test/game processes using the DLL** before rebuilding it; the extension is not an editor tool.

## Rebuild on Windows

Dependencies used for the checked binary:

- Godot 4.7.2, godot-cpp 4.5 bindings, commit `27d9dd23c83871e0619fca5dc2cddfbfd69e926a`.
- LLVM-MinGW UCRT x86_64, release `20261202`, from https://github.com/mstorsjo/llvm-mingw/releases/tag/20261202 .
- Python 3.12 and SCons. Dependencies stay in ignored `artifacts/`; no system compiler installation is required.

From the project root:

```powershell
git clone --branch 4.5 https://github.com/godotengine/godot-cpp.git artifacts/godot-cpp
git -C artifacts/godot-cpp checkout 27d9dd23c83871e0619fca5dc2cddfbfd69e926a
python -m pip install --target artifacts/build-python scons
# Extract the official LLVM-MinGW archive under artifacts/toolchain, then:
powershell -ExecutionPolicy Bypass -File tools/build_native.ps1
```

`build_profile.json` trims the binding library to the classes needed by the kernel. The build script adds a missing standard `<cstdlib>` include to the local binding checkout for current Clang. Source and binary are kept together; `.os` and SCons intermediates are ignored. `third_party/godot-cpp.LICENSE.md` covers the linked bindings.

Validation:

```powershell
& $godot --headless --path . --script res://tests/native_motor_parity.gd -- --mute-audio
```

The parity test compares 4,800 ticks across GM, Dom, tank and aircraft configurations, including ground/forest, water, space, boost/overheat, burn, evasion, knockback, guard and channelled actions. A prototype native weapon-timer loop was measured and removed because bridging its arrays cost more than the typed GDScript loop.

## v019

Caches startup acceleration parameters, replaces repeated script predicate calls with equivalent native checks, and skips unused lunge calculations. Movement/weapon authority remains unchanged; Android keeps the GDScript fallback. The script/native parity suite verifies identical movement, boost, guard, evasion and inertia results.
