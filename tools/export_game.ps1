# Exports a game project to a playable build. Needs Godot export templates (Editor > Manage Export Templates).
#   .\tools\export_game.ps1 -Game res://samples/thistlewick -Preset "Windows Desktop" -Out dist/thistlewick.exe
# Presets: "Windows Desktop", "Linux", "macOS", "Web" (see export_presets.cfg).
param(
  [Parameter(Mandatory)][string]$Game,
  [Parameter(Mandatory)][string]$Preset,
  [Parameter(Mandatory)][string]$Out,
  [string]$Godot = "godot"
)
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
  # The runtime plays the folder named by this project setting.
  (Get-Content project.godot -Raw) -replace 'game_path="[^"]*"', "game_path=`"$Game`"" | Set-Content project.godot -NoNewline
  New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
  & $Godot --headless --path . --export-release $Preset $Out
  exit $LASTEXITCODE
} finally { Pop-Location }
