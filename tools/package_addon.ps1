# Builds dist/quipquest-<version>.zip containing addons/quipquest/ (copy it into any Godot project's addons/ folder).
# -RuntimeOnly leaves out the editor (smaller; enough to play games).
param([switch]$RuntimeOnly)
$root = Split-Path -Parent $PSScriptRoot
$cfg = Get-Content (Join-Path $root "addons/quipquest/plugin.cfg") -Raw
$version = ([regex]::Match($cfg, 'version="([^"]+)"')).Groups[1].Value
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null
$name = if ($RuntimeOnly) { "quipquest-runtime-$version.zip" } else { "quipquest-$version.zip" }
$zip = Join-Path $dist $name
if (Test-Path $zip) { Remove-Item $zip }
$stage = Join-Path ([System.IO.Path]::GetTempPath()) ("qq_stage_" + [guid]::NewGuid())
New-Item -ItemType Directory -Force "$stage/addons" | Out-Null
Copy-Item (Join-Path $root "addons/quipquest") "$stage/addons/quipquest" -Recurse
if ($RuntimeOnly) {
  Remove-Item "$stage/addons/quipquest/editor" -Recurse -Force
  # the full plugin script loads the editor; the runtime-only package carries an empty one
  Set-Content "$stage/addons/quipquest/plugin.gd" "@tool`nextends EditorPlugin`n" -NoNewline
}
Get-ChildItem "$stage/addons/quipquest" -Recurse -Include "*.uid","*.import" | Remove-Item -Force
Compress-Archive -Path "$stage/addons" -DestinationPath $zip
Remove-Item $stage -Recurse -Force
Write-Host "Wrote $zip"
