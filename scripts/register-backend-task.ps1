# scripts/register-backend-task.ps1 - 스테이징 PC에서 사람이 한 번만 실행: 백엔드를 실행할 작업 스케줄러 작업을 등록한다
# 관리자 PowerShell에서: .\scripts\register-backend-task.ps1 -Root C:\eduhub-staging\backend -User <러너 서비스 계정>
# 붙여 넣어 실행할 때는 -Root를 꼭 지정한다 (기본값은 이 파일 위치 기준이라 붙여 넣으면 의미가 없다)
# PC가 켜지면 자동으로 시작하고, 죽으면 1분 간격으로 최대 3번 다시 시작한다 (그 뒤는 사람이 Start-ScheduledTask).
# 배포 스크립트는 이 작업을 멈추고(Stop) 켠다(Start).
# 이 파일은 UTF-8 BOM으로 저장한다 (Windows PowerShell 5.1에서 한글이 깨지지 않게)
param(
    [string]$Root,                                          # 기본: 프로젝트 루트의 run\backend
    [string]$TaskName = 'EduHubBackend',
    [string]$JavaExe,                                       # JDK 21 이상의 java.exe 전체 경로. 기본: 시스템 PATH의 java.exe
    [string]$SpringProfile = 'staging',
    [Parameter(Mandatory = $true)][string]$User,            # self-hosted runner 서비스와 같은 계정을 권장
    [SecureString]$Password                                 # 주면 비밀번호 창을 띄우지 않는다 (setup-staging-pc.ps1이 사용)
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1은 param 기본값 계산 때 $PSScriptRoot가 비어 있을 수 있어 본문에서 정한다
if (-not $Root) { $Root = Join-Path $PSScriptRoot '..\run\backend' }
if (-not $JavaExe) {
    $found = Get-Command java.exe -ErrorAction SilentlyContinue
    if (-not $found) { throw "java.exe를 찾을 수 없습니다. JDK 21 이상을 시스템 PATH에 두거나 -JavaExe <java.exe 전체 경로>로 지정하세요." }
    $JavaExe = $found.Source
}
if (-not (Test-Path -LiteralPath $JavaExe)) { throw "java.exe가 없습니다: $JavaExe (JDK 21 이상의 java.exe 경로를 -JavaExe로 지정하세요)" }
$Root = (New-Item -ItemType Directory -Force -Path $Root).FullName
New-Item -ItemType Directory -Force -Path (Join-Path $Root 'releases'), (Join-Path $Root 'logs'), (Join-Path $Root 'config') | Out-Null

$argLine = "-jar `"$Root\current.jar`" --spring.profiles.active=$SpringProfile --logging.file.name=`"$Root\logs\eduhub.log`""
$action = New-ScheduledTaskAction -Execute $JavaExe -Argument $argLine -WorkingDirectory $Root
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
if ($Password) { $cred = New-Object System.Management.Automation.PSCredential($User, $Password) }
else { $cred = Get-Credential -UserName $User -Message "작업을 실행할 계정($User)의 비밀번호" }
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
    -User $cred.UserName -Password $cred.GetNetworkCredential().Password -RunLevel Limited -Force | Out-Null
Write-Host "등록 완료: 작업 '$TaskName' → $JavaExe $argLine (작업 폴더 $Root)"
Write-Host "처음 한 번은 jar가 없으므로 배포 스크립트(deploy-backend.ps1 -Jar ...)로 첫 버전을 배포하세요."
Write-Host ""
Write-Host "다음을 확인하세요 (이 스크립트는 실행하지 않습니다):"
Write-Host " (a) 러너 계정이 $Root 에 쓰기 권한이 있어야 합니다. 관리자 PowerShell에서 예:"
Write-Host "     icacls `"$Root`" /grant `"${User}:(OI)(CI)M`""
Write-Host " (b) 로컬 계정에는 '일괄 작업으로 로그온' 권한이 필요합니다. 작업 등록이 이 권한을 부여하지만 정책상 막히면 IT에 문의하세요."
Write-Host " (c) 러너 계정으로 Stop-/Start-ScheduledTask가 되는지 Runner Check 또는 첫 배포에서 확인하세요."
