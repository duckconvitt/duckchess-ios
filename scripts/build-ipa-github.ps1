param(
    [Parameter(Mandatory=$true)]
    [string]$GitHubRepoUrl
)

$ErrorActionPreference = "Stop"
$iosDir = Split-Path -Parent $PSScriptRoot
Set-Location $iosDir

if (-not (Test-Path ".git")) {
    git init
    git branch -M main
}

$existingRemote = git remote get-url origin 2>$null
if (-not $existingRemote) {
    git remote add origin $GitHubRepoUrl
} else {
    git remote set-url origin $GitHubRepoUrl
}

git add -A
$pendingChanges = git status --porcelain
if ($pendingChanges) {
    git commit -m "feat(ios): build DuckChess Live iOS v2.3 IPA"
}
git push -u origin main --force

Write-Host ""
Write-Host "Da push ban iOS v2.3 len GitHub thanh cong!"
Write-Host "Hay mo tab 'Actions' tren GitHub -> tai goi 'DuckChessLive-iOS-IPA' -> nap DuckChessLive.ipa qua Sideloadly / AltStore!"
