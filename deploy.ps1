# Kopierar enbart addon-filerna (inte mcp_server) till din WoW Forever AddOns-mapp
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverQuestXP"
New-Item -ItemType Directory -Force -Path $dest | Out-Null
$files = @("ForeverQuestXP.toc", "Core.lua", "Collector.lua", "Gear.lua", "Professions.lua", "Combat.lua", "HUD.lua", "UI.lua", "README.md")
foreach ($f in $files) {
    $src = Join-Path $PSScriptRoot $f
    if (-not (Test-Path $src)) {
        Write-Error "Missing required addon file: $src"
        exit 1
    }
    Copy-Item -Path $src -Destination $dest -Force
}
Write-Host "Deployed ForeverQuestXP to $dest" -ForegroundColor Green
