# Runs every headless suite. Usage: .\tests\run_all.ps1 [-Godot path\to\godot.exe] [-SkipCpp] [-SkipDotnet]
param([string]$Godot = "godot", [switch]$SkipCpp, [switch]$SkipDotnet)
& $Godot --headless --path . --import 2>&1 | Out-Null
foreach ($t in "run_unit", "run_conformance", "run_editor_tests", "run_ui_tests", "run_kitchen_rebuild", "run_locked_room", "run_parser", "run_search_tests") {
  & $Godot --headless --path . --script "tests/$t.gd"
  if ($LASTEXITCODE -ne 0) { Write-Host "FAILED: $t"; exit 1 }
}
$root = (Get-Location).Path
if (-not $SkipDotnet) {   # the C# core (Unity runtime), run with plain .NET
  dotnet run --project runtimes/dotnet/Conformance -- --root $root
  if ($LASTEXITCODE -ne 0) { Write-Host "FAILED: C# conformance"; exit 1 }
}
if (-not $SkipCpp) {      # the C++ core (Unreal runtime), built stand-alone with MSVC
  cmd /c "runtimes\unreal\conformance\build.bat" | Out-Null
  & runtimes\unreal\conformance\out\conformance.exe --root $root
  if ($LASTEXITCODE -ne 0) { Write-Host "FAILED: C++ conformance"; exit 1 }
}
