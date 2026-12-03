# scripts/deploy-backend.ps1 - 백엔드 jar를 스테이징 PC에 배포(교체)하거나 되돌린다 (Windows PowerShell 5.1 이상)
# 사용:
#   .\scripts\deploy-backend.ps1 -Jar <eduhub-<버전>.jar> -Root C:\eduhub-staging\backend    새 버전 배포
#   .\scripts\deploy-backend.ps1 -Rollback -Root ...                                         직전 버전으로 (한 단계)
#   .\scripts\deploy-backend.ps1 -Version <버전> -Root ...                                   보관된 특정 버전으로 (두 단계 이상 전)
# 백엔드는 작업 스케줄러 작업(register-backend-task.ps1로 한 번 등록)이 <Root>\current.jar를 실행한다.
# 설정 파일 <Root>\config\application.properties:
#   - 환경 변수 DB_URL, DB_USERNAME, DB_PASSWORD, EDUHUB_JWT_SECRET 넷이 모두 있을 때만 새로 쓴다 (EDUHUB_WEB_ROOT는 선택)
#   - 넷 모두 없으면 건드리지 않는다 (setup-staging-pc.ps1이 만든 파일을 그대로 사용). 일부만 있으면 오류로 중단한다
#   - 설정 파일의 내용은 출력하지 않는다
# 이 파일은 UTF-8 BOM으로 저장한다 (Windows PowerShell 5.1에서 한글이 깨지지 않게)
param(
    [string]$Jar,
    [switch]$Rollback,
    [string]$Version,
    [string]$Root,                                                 # 예: C:\eduhub-staging\backend. 기본: 프로젝트 루트의 run\backend
    [string]$TaskName = 'EduHubBackend',
    [string]$HealthUrl = 'http://localhost:8080/api/health',
    [int]$Keep = 5,                                                # releases에 남길 버전 수
    [int]$StopWaitSec = 60,                                        # 중지 대기 한도(초). 시험에서 줄일 수 있다
    [int]$StartWaitSec = 180                                       # 기동·응답 대기 한도(초). 전환 1회 최악 약 4분, 복구 포함 약 8분 (잡 제한 20분)
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1은 param 기본값 계산 때 $PSScriptRoot가 비어 있을 수 있어 본문에서 정한다
if (-not $Root) { $Root = Join-Path $PSScriptRoot '..\run\backend' }
$modes = @([bool]$Jar, [bool]$Rollback, [bool]$Version) | Where-Object { $_ }
if (@($modes).Count -ne 1) { throw '-Jar, -Rollback, -Version 중 정확히 하나를 지정하세요' }

$releases = Join-Path $Root 'releases'
$current = Join-Path $Root 'current.jar'
$cfg = Join-Path $Root 'config\application.properties'

# 설정 파일을 새로 쓸지 먼저 판단한다 (일부만 있으면 아무것도 바꾸기 전에 중단)
$cfgKeys = 'DB_URL', 'DB_USERNAME', 'DB_PASSWORD', 'EDUHUB_JWT_SECRET'
$given = @($cfgKeys | Where-Object { [Environment]::GetEnvironmentVariable($_) })
if ($given.Count -gt 0 -and $given.Count -lt $cfgKeys.Count) {
    $missing = ($cfgKeys | Where-Object { $given -notcontains $_}) -join ', '
    throw "설정 값이 일부만 넘어왔습니다. 없는 항목: $missing (넷 모두 주거나, 넷 모두 비워 기존 설정 파일을 쓰세요)"
}
$writeCfg = ($given.Count -eq $cfgKeys.Count)

New-Item -ItemType Directory -Force -Path $releases, (Join-Path $Root 'logs'), (Join-Path $Root 'config') | Out-Null
$cfgChanged = $false
$cfgHadOld = $false

function Read-Mark([string]$Name) { $f = Join-Path $Root $Name; if (Test-Path $f) { (Get-Content $f -Raw).Trim() } else { '' } }
function Write-Mark([string]$Name, [string]$Value) {
    $f = Join-Path $Root $Name
    if ($Value) { Set-Content -Path $f -Value $Value -Encoding ASCII } elseif (Test-Path $f) { Remove-Item $f }
}
function Release-Path([string]$Ver) { Join-Path $releases "eduhub-$Ver.jar" }
$CoursesUrl = $HealthUrl -replace '/api/health/?$', '/api/v1/courses'
function Test-Url([string]$Url, [int]$Sec = 10) { try { (Invoke-WebRequest -UseBasicParsing -TimeoutSec $Sec -Uri $Url).StatusCode -eq 200 } catch { $false } }
function Test-Up { Test-Url $HealthUrl 10 }                           # 프로세스가 떠 있는지 (헬스)
function Test-Ready { (Test-Url $HealthUrl 5) -and (Test-Url $CoursesUrl 5) }   # 성공 기준: 헬스 200 다음 과정 목록 200 (기동 대기 중 요청은 5초 제한)
function Test-Version([string]$Ver) { if ($Ver -notmatch '^[0-9A-Za-z._-]+$') { throw "버전에 쓸 수 없는 문자가 있습니다: $Ver" } }

# 비밀 값 환경 변수로 설정 파일을 새로 쓴다. 작업 폴더가 <Root>라서 Spring Boot가 <Root>\config\application.properties를 자동으로 읽는다
function Write-Config {
    if (-not $writeCfg) { return }
    $script:cfgHadOld = (Test-Path $cfg)
    if ($script:cfgHadOld) { Copy-Item $cfg "$cfg.prev" -Force }  # 실패하면 되돌리도록 이전 파일을 남긴다
    $script:cfgChanged = $true                                    # 쓰는 도중 예외가 나도 복원 대상이 되도록 먼저 표시
    # properties 형식이라 값의 백슬래시는 두 개로. 웹 폴더 경로는 \ 를 / 로 (setup-staging-pc.ps1과 같은 형식)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($k in $cfgKeys) { $lines.Add("$k=$([Environment]::GetEnvironmentVariable($k) -replace '\\', '\\')") }
    if ($env:EDUHUB_WEB_ROOT) { $lines.Add("EDUHUB_WEB_ROOT=$($env:EDUHUB_WEB_ROOT -replace '\\', '/')") }
    # BOM 없는 UTF-8로 쓴다. Windows PowerShell 5.1의 Set-Content -Encoding UTF8은 파일 앞에 BOM을 붙이고,
    # 그러면 Spring Boot가 첫 줄의 키(DB_URL)를 읽지 못해 기동에 실패한다
    $cfgPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($cfg)   # .NET은 상대 경로를 다르게 해석하므로 절대 경로로
    [System.IO.File]::WriteAllLines($cfgPath, [string[]]$lines.ToArray(), (New-Object System.Text.UTF8Encoding $false))
}

# 이번 실행에서 바꾼 설정 파일을 원래대로 (원래 없던 파일이면 지운다). 바꾸지 않았으면 아무것도 안 한다
function Restore-Config {
    if (-not $cfgChanged) { return }
    if (Test-Path "$cfg.prev") { Copy-Item "$cfg.prev" $cfg -Force; Remove-Item "$cfg.prev" -Force }
    elseif (-not $cfgHadOld -and (Test-Path $cfg)) { Remove-Item $cfg -Force }
    $script:cfgChanged = $false
}

# 실행 중인 백엔드를 멈추고 <Ver>의 jar로 바꿔 다시 켠다. 성공하면 $true
function Switch-To([string]$Ver) {
    $jarPath = Release-Path $Ver
    if (-not (Test-Path $jarPath)) { throw "보관된 버전이 없습니다: $jarPath" }
    Stop-ScheduledTask -TaskName $TaskName
    $sw = [Diagnostics.Stopwatch]::StartNew()                          # 이전 프로세스가 끝날 때까지 (경과 시간 기준)
    while ((Test-Up) -and $sw.Elapsed.TotalSeconds -lt $StopWaitSec) { Start-Sleep 1 }
    if (Test-Up) { throw "백엔드가 멈추지 않습니다 (작업 '$TaskName'이 아닌 다른 프로세스가 8080을 쓰는지 확인)" }
    for ($i = 1; $i -le 10; $i++) {                                  # Windows가 jar를 잠깐 잠그고 있을 수 있다
        try { Copy-Item $jarPath $current -Force; break } catch { if ($i -eq 10) { throw }; Start-Sleep 1 }
    }
    Start-ScheduledTask -TaskName $TaskName
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $StartWaitSec) {
        if (Test-Ready) { return $true }
        # 프로세스가 이미 끝났으면(잘못된 jar, 설정 오류) 기다리지 않고 실패
        if ($sw.Elapsed.TotalSeconds -ge 5 -and (Get-ScheduledTask -TaskName $TaskName).State -ne 'Running') { return $false }
        Start-Sleep 1
    }
    return $false
}

function Log([string]$Text) {
    Add-Content -Path (Join-Path $Root 'deploy-history.log') -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Text" -Encoding UTF8
    Write-Host $Text
}

$old = Read-Mark 'current.txt'
if ($Rollback) {
    $target = Read-Mark 'previous.txt'
    if (-not $target) { throw '되돌릴 이전 버전이 없습니다 (롤백은 한 단계만. 더 이전은 -Version <버전>)' }
} elseif ($Version) {
    Test-Version $Version
    $target = $Version
} else {
    if (-not (Test-Path $Jar)) { throw "배포할 jar가 없습니다: $Jar" }
    $name = Split-Path $Jar -Leaf
    if ($name -notmatch '^eduhub-(.+)\.jar$') { throw "jar 이름은 eduhub-<버전>.jar 이어야 합니다: $name" }
    $target = $Matches[1]
    Test-Version $target
    Copy-Item $Jar (Release-Path $target) -Force
}
if (-not (Test-Path (Release-Path $target))) { throw "보관된 버전이 없습니다: $(Release-Path $target)" }

$ok = $false; $err = ''
try { Write-Config; $ok = Switch-To $target } catch { $err = $_.Exception.Message }   # 예외도 실패로 보고 같은 복구 경로를 탄다
if ($ok) {
    if (Test-Path "$cfg.prev") { Remove-Item "$cfg.prev" -Force }      # 성공하면 이전 설정 사본은 지운다
    Write-Mark 'current.txt' $target
    if ($Rollback) { Write-Mark 'previous.txt' ''; Write-Mark 'broken.txt' $old }   # 롤백은 한 단계만
    else { Write-Mark 'broken.txt' ''; if ($old -and $old -ne $target) { Write-Mark 'previous.txt' $old } }
    Log "배포 완료: $target (이전: $(if ($old) { $old } else { '없음' }))$(if ($Rollback) { ' [롤백]' })"
} else {
    Write-Mark 'broken.txt' $target
    $why = if ($err) { "오류: $err" } else { "$HealthUrl, $CoursesUrl 가 200으로 응답하지 않음" }
    Restore-Config                                                     # 바꾼 설정은 항상 원래대로
    if ($old) {                                                        # 이전 버전이 있으면 (같은 버전이어도) 항상 되돌려 본다
        Log "실패: $target ($why). $old 로 되돌립니다. 로그: $Root\logs\eduhub.log"
        try { if (-not (Switch-To $old)) { Log "되돌린 $old 도 응답하지 않습니다. 런북의 수동 절차로 확인하세요" } }
        catch { Log "되돌리기 실패: $($_.Exception.Message). 런북의 수동 절차로 확인하세요" }
    } else {
        Log "실패: $target ($why). 되돌릴 이전 버전이 없습니다(첫 배포). 백엔드가 멈춘 채 끝나지 않도록 현재 jar로 작업을 다시 시작해 봅니다. 로그: $Root\logs\eduhub.log"
        try { if (Test-Path $current) { Start-ScheduledTask -TaskName $TaskName } }
        catch { Log "작업 시작 실패: $($_.Exception.Message). 런북의 수동 절차로 확인하세요" }
    }
    exit 1
}

# 오래된 버전 정리: 최근 $Keep개와 현재·직전 버전은 남긴다
$protect = @((Read-Mark 'current.txt'), (Read-Mark 'previous.txt')) | Where-Object { $_ } | ForEach-Object { "eduhub-$_.jar" }
Get-ChildItem $releases -Filter 'eduhub-*.jar' | Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $Keep | Where-Object { $protect -notcontains $_.Name } | Remove-Item
