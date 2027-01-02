# Kopierar enbart addon-filerna (enligt ForeverQuestXP.toc) till din WoW Forever AddOns-mapp
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverQuestXP"
New-Item -ItemType Directory -Force -Path $dest | Out-Null

$tocPath = Join-Path $PSScriptRoot "ForeverQuestXP.toc"
if (-not (Test-Path $tocPath)) {
    Write-Error "Missing required TOC file: $tocPath"
    exit 1
}

$files = @("ForeverQuestXP.toc")
foreach ($rawLine in Get-Content -Path $tocPath -Encoding UTF8) {
    $line = $rawLine.Trim()
    if (-not $line -or $line.StartsWith("#")) {
        continue
    }
    $files += ($line -replace "/", "\")
}

foreach ($f in $files) {
    $src = Join-Path $PSScriptRoot $f
    if (-not (Test-Path $src)) {
        Write-Error "Missing required addon file: $src"
        exit 1
    }
    $target = Join-Path $dest $f
    $targetDir = Split-Path -Parent $target
    if ($targetDir -and -not (Test-Path $targetDir)) {
        New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    }
    Copy-Item -Path $src -Destination $target -Force
}

Write-Host "Deployed ForeverQuestXP ($($files.Count) files) to $dest" -ForegroundColor Green
