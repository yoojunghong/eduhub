# scripts/setup-staging-pc.ps1 - 스테이징 PC를 한 번에 준비한다 (교육용. 7회차 7-1의 사람 몫을 스크립트로)
# 관리자 PowerShell에서: powershell -ExecutionPolicy Bypass -File .\scripts\setup-staging-pc.ps1
# 하는 일 (여러 번 실행해도 된다. 이미 된 단계는 건너뛴다):
#   0) 사전 점검: winget, JDK 21(시스템 PATH)
#   1) 폴더 <Root>\backend\{releases,logs,config}, <Root>\web, <Root>\actions-runner, <Root>\admin(관리자만)
#   2) 비밀번호·JWT 키를 이 PC에서 무작위로 만들어 <Root>\admin\credentials.txt에 보관. 화면에 출력하지 않는다
#   3) 로컬 계정 eduhub-runner (러너 서비스와 백엔드 작업이 도는 계정, 관리자 아님)
#   4) PowerShell 실행 정책 RemoteSigned (LocalMachine)
#   5) PostgreSQL 16 설치(winget) + UTF8 DB·계정 eduhub_staging
#   6) <Root>\backend\config\application.properties (BOM 없이, 관리자·SYSTEM·러너 계정만 읽기)
#   7) <Root>에 러너 계정 쓰기 권한
#   8) GitHub Actions 러너 설치(SHA256 확인) + 서비스 등록 (이름표 eduhub-staging) - 등록 토큰만 사람이 붙여 넣는다
#   9) 작업 스케줄러 작업 EduHubBackend (register-backend-task.ps1)
# GitHub의 staging Secret은 쓰지 않는다: 배포 스크립트는 Secret이 없으면 이 PC의 config\application.properties를 그대로 쓴다
# 한계(교육용): 설치 중 잠시 명령줄 인자에 임시 비밀번호가 보일 수 있다 → postgres 관리자 비밀번호는 설치 직후 바꾼다
# 이 파일은 UTF-8 BOM으로 저장한다 (Windows PowerShell 5.1에서 한글이 깨지지 않게)
param(
    [string]$Root = 'C:\eduhub-staging',
    [string]$RunnerUser = 'eduhub-runner',
    [string]$RepoUrl = 'https://github.com/yoojunghong/eduhub',
    [string]$RunnerLabel = 'eduhub-staging',
    [string]$DbName = 'eduhub_staging'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # 5.1의 진행 막대는 내려받기를 매우 느리게 한다
$identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw '관리자 PowerShell에서 실행하세요.' }

function Write-Step([string]$Text) { Write-Host ''; Write-Host "== $Text" -ForegroundColor Cyan }
function New-RandomText([int]$Length) {
    # 영문·숫자만 (JDBC·properties·명령줄에서 이스케이프 문제가 없게). 대문자·소문자·숫자를 각각 1개 이상 (암호 복잡도 정책)
    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789')
    $all = -join $sets
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        do {
            $sb = New-Object Text.StringBuilder
            while ($sb.Length -lt $Length) {
                $b = New-Object byte[] 1; $rng.GetBytes($b)
                if ($b[0] -lt (256 - (256 % $all.Length))) { [void]$sb.Append($all[$b[0] % $all.Length]) }   # 편향 없이
            }
            $s = $sb.ToString()
        } until (($s -cmatch '[A-Z]') -and ($s -cmatch '[a-z]') -and ($s -match '[0-9]'))
        $s
    } finally { $rng.Dispose() }
}
function Write-NoBom([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding $false)) }
function Invoke-Icacls {
    & icacls @args | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls 실패 (exit $LASTEXITCODE): $($args -join ' ')" }
}
$adminsSid = '*S-1-5-32-544'; $systemSid = '*S-1-5-18'

# 0) 사전 점검
Write-Step '0/9 사전 점검'
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw 'winget이 없습니다. Microsoft Store에서 "앱 설치 관리자(App Installer)"를 설치한 뒤 다시 실행하세요.' }
$java = Get-Command java.exe -ErrorAction SilentlyContinue
if (-not $java) { throw 'java.exe가 없습니다. JDK 21을 설치하고 시스템 PATH에 둔 뒤 새 관리자 창에서 다시 실행하세요.' }
if ($java.Source -like 'C:\Users\*') { throw "java.exe가 사용자 폴더에 있습니다($($java.Source)). 러너 계정이 실행할 수 없으니 JDK 21을 Program Files에 설치하세요." }
Write-Host "  winget OK, java: $($java.Source)"

# 1) 폴더 - admin 폴더는 비밀 파일을 쓰기 전에 먼저 잠근다
Write-Step '1/9 폴더'
$backend = Join-Path $Root 'backend'; $web = Join-Path $Root 'web'; $runnerDir = Join-Path $Root 'actions-runner'; $adminDir = Join-Path $Root 'admin'
$configDir = Join-Path $backend 'config'
foreach ($d in @($backend, "$backend\releases", "$backend\logs", $configDir, $web, $runnerDir, $adminDir)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}
# <Root> 전체를 C:\의 기본 권한(Authenticated Users 수정 가능)에서 끊는다: 관리자·SYSTEM만 (러너 계정은 7단계에서 추가)
# 그렇지 않으면 다른 로컬 사용자가 jar·러너 실행 파일을 바꿔 러너 계정 권한(비밀 파일 읽기)을 얻을 수 있다
Invoke-Icacls $Root /inheritance:r /grant:r "${adminsSid}:(OI)(CI)F" "${systemSid}:(OI)(CI)F"
Invoke-Icacls $adminDir /inheritance:r /grant:r "${adminsSid}:(OI)(CI)F" "${systemSid}:(OI)(CI)F"
Write-Host "  $Root (관리자·SYSTEM만)"

# 2) 비밀 값 (있으면 그대로 다시 쓴다)
Write-Step '2/9 비밀 값 (화면에 출력하지 않음)'
$credFile = Join-Path $adminDir 'credentials.txt'
$cred = @{}
if (Test-Path -LiteralPath $credFile) {
    Get-Content -LiteralPath $credFile | Where-Object { $_ -match '^[A-Z_]+=' } | ForEach-Object { $k, $v = $_ -split '=', 2; $cred[$k] = $v }
}
$oldRunnerPw = $cred['RUNNER_ACCOUNT_PASSWORD']
foreach ($k in 'POSTGRES_SUPERUSER_PASSWORD', 'DB_PASSWORD', 'RUNNER_ACCOUNT_PASSWORD') { if (-not $cred[$k]) { $cred[$k] = New-RandomText 24 } }
if (-not $cred['EDUHUB_JWT_SECRET']) { $cred['EDUHUB_JWT_SECRET'] = New-RandomText 64 }
function Save-Credentials {
    $lines = @('# 스테이징 PC 비밀 값 (setup-staging-pc.ps1이 만듦). 관리자만 읽을 수 있다. 저장소·채팅에 올리지 않는다')
    foreach ($k in 'POSTGRES_SUPERUSER_PASSWORD', 'DB_PASSWORD', 'EDUHUB_JWT_SECRET', 'RUNNER_ACCOUNT_PASSWORD') { $lines += "$k=$($cred[$k])" }
    Write-NoBom $credFile (($lines -join "`r`n") + "`r`n")
}
Save-Credentials
Write-Host "  $credFile (관리자만)"

# 3) 러너 계정
Write-Step "3/9 로컬 계정 $RunnerUser"
$runnerPw = ConvertTo-SecureString $cred['RUNNER_ACCOUNT_PASSWORD'] -AsPlainText -Force
if (Get-LocalUser -Name $RunnerUser -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $RunnerUser -Password $runnerPw -PasswordNeverExpires $true
    Write-Host '  이미 있음 (비밀번호를 보관 값으로 맞춤)'
} else {
    New-LocalUser -Name $RunnerUser -Password $runnerPw -PasswordNeverExpires -UserMayNotChangePassword `
        -Description 'EduHub staging runner + backend' | Out-Null
    Write-Host '  만듦'
}
$runnerAccount = "$env:COMPUTERNAME\$RunnerUser"
if (-not (Get-LocalGroupMember -SID 'S-1-5-32-545' | Where-Object { $_.Name -eq $runnerAccount })) { Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $RunnerUser }
if (Get-LocalGroupMember -SID 'S-1-5-32-544' | Where-Object { $_.Name -eq $runnerAccount }) { throw "$RunnerUser 가 Administrators 그룹에 있습니다. 러너 계정은 관리자가 아니어야 합니다. 그룹에서 뺀 뒤 다시 실행하세요." }
Write-Host '  Users 그룹, 관리자 아님'

# 4) 실행 정책
Write-Step '4/9 PowerShell 실행 정책'
# 이 창은 -ExecutionPolicy Bypass로 떠서 "더 구체적인 범위가 재정의" 알림이 나오지만 LocalMachine 값은 바뀐다 → 알림은 무시
try { Set-ExecutionPolicy RemoteSigned -Scope LocalMachine -Force -ErrorAction Stop } catch [System.Security.SecurityException] { }
Write-Host "  LocalMachine: $(Get-ExecutionPolicy -Scope LocalMachine)"

# 5) PostgreSQL 16
Write-Step '5/9 PostgreSQL 16'
$psqlPath = 'C:\Program Files\PostgreSQL\16\bin\psql.exe'
$pgReady = 'C:\Program Files\PostgreSQL\16\bin\pg_isready.exe'
if (-not (Test-Path -LiteralPath $psqlPath)) {
    Write-Host '  설치 중 (winget, 몇 분 걸림)...'
    $override = "--mode unattended --unattendedmodeui none --superpassword $($cred['POSTGRES_SUPERUSER_PASSWORD']) --serverport 5432 --locale C --disable-components pgAdmin,stackbuilder"
    winget install --id PostgreSQL.PostgreSQL.16 -e --silent --accept-package-agreements --accept-source-agreements --override $override | Out-Null
    if (-not (Test-Path -LiteralPath $psqlPath)) { throw 'PostgreSQL 16 설치를 확인하지 못했습니다. 직접 설치한 뒤 credentials.txt의 POSTGRES_SUPERUSER_PASSWORD를 그 비밀번호로 바꾸고 다시 실행하세요.' }
    $justInstalled = $true
} else { Write-Host "  이미 있음: $psqlPath"; $justInstalled = $false }
for ($i = 0; $i -lt 30; $i++) { & $pgReady -h localhost -p 5432 -q; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 2 }
if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL이 5432에서 응답하지 않습니다. 서비스(postgresql-x64-16)를 확인하세요.' }

# psql에 SQL은 표준 입력으로 넘긴다 (비밀번호가 명령줄에 남지 않게)
function Invoke-Psql([string]$Sql, [string]$Database = 'postgres') {
    $env:PGPASSWORD = $cred['POSTGRES_SUPERUSER_PASSWORD']
    try {
        $out = $Sql | & $psqlPath -U postgres -h localhost -d $Database -v ON_ERROR_STOP=1 -q -tA -f -
        if ($LASTEXITCODE -ne 0) { throw 'psql 실패. 이미 다른 비밀번호로 설치된 PostgreSQL이면 credentials.txt의 POSTGRES_SUPERUSER_PASSWORD를 그 값으로 바꾸고 다시 실행하세요.' }
        $out
    } finally { Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue }
}
if ($justInstalled) {
    # 설치 명령줄에 보였던 관리자 비밀번호를 새 값으로 바꾼다
    $newSuper = New-RandomText 24
    Invoke-Psql "ALTER USER postgres PASSWORD '$newSuper';" | Out-Null
    $cred['POSTGRES_SUPERUSER_PASSWORD'] = $newSuper; Save-Credentials
}
$dbPw = $cred['DB_PASSWORD']
Invoke-Psql "DO `$`$ BEGIN IF EXISTS (SELECT FROM pg_roles WHERE rolname = '$DbName') THEN ALTER ROLE $DbName LOGIN PASSWORD '$dbPw'; ELSE CREATE ROLE $DbName LOGIN PASSWORD '$dbPw'; END IF; END `$`$;" | Out-Null
$exists = Invoke-Psql "SELECT 1 FROM pg_database WHERE datname = '$DbName';"
if ("$exists".Trim() -ne '1') { Invoke-Psql "CREATE DATABASE $DbName OWNER $DbName ENCODING 'UTF8' TEMPLATE template0;" | Out-Null }
$enc = Invoke-Psql "SELECT pg_encoding_to_char(encoding) FROM pg_database WHERE datname = '$DbName';"
Write-Host "  DB·계정 $DbName 준비됨 (encoding $("$enc".Trim()))"

# 6) 백엔드 설정 파일 (BOM 없이. properties에서 \는 이스케이프라 경로는 /로)
Write-Step '6/9 backend\config\application.properties'
$props = @(
    '# setup-staging-pc.ps1이 만듦. staging 프로필의 ${DB_URL} 등을 채운다. 출력·커밋 금지',
    "DB_URL=jdbc:postgresql://localhost:5432/$DbName",
    "DB_USERNAME=$DbName",
    "DB_PASSWORD=$dbPw",
    "EDUHUB_JWT_SECRET=$($cred['EDUHUB_JWT_SECRET'])",
    "EDUHUB_WEB_ROOT=$($web -replace '\\', '/')"
)
# config 폴더는 관리자·SYSTEM·러너 계정만 (다른 로컬 사용자가 읽지 못하게). 파일을 쓰기 전에 잠근다
Invoke-Icacls $configDir /inheritance:r /grant:r "${adminsSid}:(OI)(CI)F" "${systemSid}:(OI)(CI)F" "${runnerAccount}:(OI)(CI)M"
Write-NoBom (Join-Path $configDir 'application.properties') (($props -join "`n") + "`n")
Write-Host '  썼음 (내용은 출력하지 않음)'

# 7) 러너 계정 쓰기 권한 (admin·config는 상속을 끊어 따로 정함)
Write-Step "7/9 $Root 쓰기 권한 → $RunnerUser"
Invoke-Icacls $Root /grant "${runnerAccount}:(OI)(CI)M"
# 확인: 하위 어디에도 Authenticated Users / Everyone / Users 권한이 남아 있으면 중단
$leak = & icacls $Root /T /C 2>$null | Select-String -Pattern 'Authenticated Users|Everyone|BUILTIN\\Users|NT AUTHORITY\\INTERACTIVE'
if ($leak) { $leak | Select-Object -First 5 | ForEach-Object { Write-Host "  $_" }; throw "$Root 아래에 일반 사용자 권한이 남아 있습니다." }
Write-Host '  완료 (관리자·SYSTEM·러너 계정만)'

# 8) GitHub Actions 러너
Write-Step '8/9 GitHub Actions 러너'
$svc = Get-Service 'actions.runner.*' -ErrorAction SilentlyContinue | Select-Object -First 1
if (Test-Path -LiteralPath (Join-Path $runnerDir '.runner')) {
    Write-Host '  이미 등록됨 (다시 하려면 .\config.cmd remove --token <제거 토큰> 후 이 스크립트를 다시 실행)'
    if ($svc -and $oldRunnerPw -ne $cred['RUNNER_ACCOUNT_PASSWORD']) {
        # 계정 비밀번호가 바뀌었으면 서비스에도 반영
        & sc.exe config $svc.Name obj= $runnerAccount password= $cred['RUNNER_ACCOUNT_PASSWORD'] | Out-Null
        Restart-Service $svc.Name
        Write-Host '  서비스 비밀번호를 갱신하고 다시 시작함'
    }
} else {
    $rel = Invoke-RestMethod 'https://api.github.com/repos/actions/runner/releases/latest'
    $ver = $rel.tag_name.TrimStart('v')
    $zip = Join-Path $runnerDir "actions-runner-win-x64-$ver.zip"
    if (-not (Test-Path -LiteralPath $zip)) {
        Write-Host "  내려받는 중: actions/runner v$ver (win-x64)"
        Invoke-WebRequest "https://github.com/actions/runner/releases/download/v$ver/actions-runner-win-x64-$ver.zip" -OutFile $zip -UseBasicParsing
    }
    if ($rel.body -match '<!-- BEGIN SHA win-x64 -->([0-9a-f]{64})<!-- END SHA win-x64 -->') {
        $actual = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if ($actual -ne $Matches[1]) { Remove-Item $zip; throw '러너 zip의 SHA256이 릴리스 값과 다릅니다. 중단합니다.' }
        Write-Host '  SHA256 확인됨'
    } else { throw '릴리스 노트에서 win-x64 SHA256을 찾지 못했습니다. 중단합니다.' }
    Expand-Archive -LiteralPath $zip -DestinationPath $runnerDir -Force
    Write-Host ''
    Write-Host '  GitHub 화면 (Settings → Actions → Runners → New self-hosted runner → Windows)의' -ForegroundColor Yellow
    Write-Host '  "Configure" 칸에 보이는 --token 뒤의 값을 복사해 붙여 넣고 Enter를 누르세요.' -ForegroundColor Yellow
    $token = (Read-Host '  러너 등록 토큰').Trim()
    if (-not $token) { throw '토큰이 없습니다.' }
    Push-Location $runnerDir
    try {
        & .\config.cmd --unattended --url $RepoUrl --token $token --name "$env:COMPUTERNAME-staging" --labels $RunnerLabel `
            --work _work --runasservice --windowslogonaccount $runnerAccount --windowslogonpassword $cred['RUNNER_ACCOUNT_PASSWORD'] --replace
        if ($LASTEXITCODE -ne 0) { throw "config.cmd 실패 (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
}
Get-Service 'actions.runner.*' -ErrorAction SilentlyContinue | Select-Object Name, Status | Format-Table | Out-String | Write-Host

# 9) 백엔드 작업
Write-Step '9/9 작업 스케줄러 EduHubBackend'
& (Join-Path $PSScriptRoot 'register-backend-task.ps1') -Root $backend -User $runnerAccount -Password $runnerPw -JavaExe $java.Source
# (러너 계정의 작업 시작·중지 권한은 register-backend-task.ps1이 등록할 때 넣는다)

Write-Host ''
Write-Host '완료. 다음: GitHub Actions → Runner Check → Run workflow' -ForegroundColor Green
Write-Host "비밀 값은 $credFile 에 있습니다 (관리자만)."
