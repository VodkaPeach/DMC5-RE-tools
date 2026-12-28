# Rebuild a single standalone REFramework script. Does not start or modify the game.
$ErrorActionPreference="Stop"
$out=Join-Path $PSScriptRoot '../../output/CombatLab'
New-Item -ItemType Directory -Path $out -Force | Out-Null
$source="-- CombatLab 1.0 | DMC5 | REFramework | UTF-8`nlocal function createPanel()`n"
foreach ($part in 'A:action','I:input','S:spatial','B:boxes','R:recorder') {
    $k,$n=$part.Split(':')
    $source+="local $k=(function()`n"+[IO.File]::ReadAllText("$PSScriptRoot/$n.lua")+"`nend)()`n"
}
$source+=[IO.File]::ReadAllText("$PSScriptRoot/panel.lua")
$source+="`nend`nlocal panel=createPanel()`nre.on_frame(panel.frame)`nre.on_draw_ui(panel.ui)`n"
[IO.File]::WriteAllText((Join-Path $out 'CombatLab.lua'),$source,[Text.UTF8Encoding]::new($false))

