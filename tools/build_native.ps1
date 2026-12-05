param(
 [string]$ToolchainRoot = "",
 [int]$Jobs = 8
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
 $bindings = Join-Path $projectRoot 'artifacts/godot-cpp'
 if (-not (Test-Path -LiteralPath "$bindings/SConstruct")) { throw 'Fetch the pinned godot-cpp dependency described in native/README.md first.' }
 $pythonPackages = Join-Path $projectRoot 'artifacts/build-python'
 if (-not (Test-Path -LiteralPath "$pythonPackages/SCons")) { throw 'Install SCons into artifacts/build-python as documented in native/README.md.' }
 if (-not $ToolchainRoot) { $ToolchainRoot = (Get-ChildItem -LiteralPath 'artifacts/toolchain' -Directory | Where-Object Name -Like 'llvm-mingw-*-ucrt-x86_64' | Select-Object -First 1).FullName }
 if (-not (Test-Path -LiteralPath "$ToolchainRoot/bin/clang++.exe")) { throw 'Provide -ToolchainRoot pointing to the extracted LLVM-MinGW UCRT x86_64 distribution.' }
 # Newer Clang requires the standard declaration of calloc/free in these bindings.
 $bindingSource = Join-Path $bindings 'src/godot.cpp'
 $source = [IO.File]::ReadAllText($bindingSource)
 if (-not $source.Contains('#include <cstdlib>')) { [IO.File]::WriteAllText($bindingSource,"#include <cstdlib>`n"+$source) }
 $env:PYTHONPATH = $pythonPackages
 python -m SCons -C native platform=windows target=template_release arch=x86_64 use_mingw=yes use_llvm=yes "mingw_prefix=$ToolchainRoot" build_profile=build_profile.json "-j$Jobs"
 if ($LASTEXITCODE -ne 0) { throw 'Native kernel build failed.' }
} finally { Pop-Location }
