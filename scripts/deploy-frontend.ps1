# scripts/deploy-frontend.ps1 - 빌드한 MFE 하나를 화면 폴더(기본: 프로젝트 루트의 run\web)에 배포(교체)하거나 직전 버전으로 되돌린다
# 사용: .\scripts\deploy-frontend.ps1 -App course-mfe [-Source <빌드 폴더>] [-WebRoot <화면 폴더>] [-Rollback]   (Windows PowerShell 5.1 이상)
# 이 파일은 UTF-8 BOM으로 저장한다 (Windows PowerShell 5.1에서 한글이 깨지지 않게)
param(
    [Parameter(Mandatory = $true)][ValidateSet('shell', 'course-mfe', 'enrollment-mfe')][string]$App,
    [string]$Source,                 # 기본: frontend\apps\<App>\dist
    [string]$WebRoot,                # 기본: 프로젝트 루트의 run\web (운영에서는 웹 서버의 폴더)
    [switch]$Rollback
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1은 param 기본값 계산 때 $PSScriptRoot가 비어 있을 수 있어 본문에서 정한다
if (-not $WebRoot) { $WebRoot = Join-Path $PSScriptRoot '..\run\web' }

$target = @{ 'shell' = 'shell'; 'course-mfe' = 'mfe\course'; 'enrollment-mfe' = 'mfe\enrollment' }[$App]
$dest = Join-Path $WebRoot $target
$prev = "$dest.prev"; $new = "$dest.new"; $broken = "$dest.broken"

# 폴더 이름 바꾸기. 서버가 마침 그 폴더의 파일을 읽는 중이면 Windows가 잠시 거부할 수 있어 몇 번 다시 시도한다
function Rename-Retry([string]$Path, [string]$NewPath) {
    for ($i = 1; $i -le 5; $i++) {
        try { Rename-Item -LiteralPath $Path -NewName (Split-Path $NewPath -Leaf) -ErrorAction Stop; return }
        catch { if ($i -eq 5) { throw }; Start-Sleep -Milliseconds 500 }
    }
}

if ($Rollback) {
    if (-not (Test-Path -LiteralPath $prev)) { throw "되돌릴 이전 버전이 없습니다: $prev" }
    if (Test-Path -LiteralPath $broken) { Remove-Item -LiteralPath $broken -Recurse -Force }
    $moved = $false
    if (Test-Path -LiteralPath $dest) { Rename-Retry $dest $broken; $moved = $true }
    try { Rename-Retry $prev $dest }
    catch { if ($moved -and (Test-Path -LiteralPath $broken)) { Rename-Retry $broken $dest }; throw }   # 실패하면 현재 버전을 제자리로
    Write-Host "롤백 완료: $App <- 이전 버전 ($dest). 문제가 된 버전은 $broken"
    exit 0
}

if (-not $Source) { $Source = Join-Path $PSScriptRoot "..\frontend\apps\$App\dist" }
$entry = if ($App -eq 'shell') { 'index.html' } else { 'remoteEntry.js' }
if (-not (Test-Path -LiteralPath (Join-Path $Source $entry))) { throw "빌드 결과가 없습니다: $Source\$entry (npm run build:deploy 먼저)" }

# 1) 새 버전을 옆 폴더(.new)에 모두 복사해 둔다 - 복사 도중의 반쪽 상태가 사용자에게 보이지 않게
if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
Copy-Item -LiteralPath $Source -Destination $new -Recurse
# 2) 이름만 바꿔 교체: 현재 -> .prev(롤백용으로 한 단계 보관), .new -> 현재
#    직전 보관본(.prev)은 지우지 않고 .prev.old로 옮겨 두었다가 교체가 끝난 뒤 지운다 (중간에 실패해도 롤백 보관본이 남게)
$prevOld = "$prev.old"
if (Test-Path -LiteralPath $prevOld) { Remove-Item -LiteralPath $prevOld -Recurse -Force }
if (Test-Path -LiteralPath $prev) { Rename-Retry $prev $prevOld }
try {
    if (Test-Path -LiteralPath $dest) { Rename-Retry $dest $prev }
}
catch { if (Test-Path -LiteralPath $prevOld) { Rename-Retry $prevOld $prev }; throw }   # 현재 버전은 그대로, 보관본 원복
try { Rename-Retry $new $dest }
catch {   # 실패하면 이전 버전을 제자리로, 그게 끝난 뒤에만 보관본(.prev.old)도 원복
    $err = $_
    if (Test-Path -LiteralPath $prev) {
        try { Rename-Retry $prev $dest }
        catch { throw "복구 실패: $prev 를 $dest 로 직접 옮기세요. 이전 보관본은 $prevOld 에 있습니다 (다음 배포 전에 옮길 것). 원래 오류: $err" }
    }
    if (Test-Path -LiteralPath $prevOld) { Rename-Retry $prevOld $prev }
    throw $err
}
if (Test-Path -LiteralPath $prevOld) { Remove-Item -LiteralPath $prevOld -Recurse -Force }
Write-Host "배포 완료: $App -> $dest"
