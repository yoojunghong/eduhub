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
$userSid = (New-Object Security.Principal.NTAccount $cred.UserName).Translate([Security.Principal.SecurityIdentifier]).Value

# 'Password' 로그온 작업은 실행 계정에 '일괄 작업으로 로그온'(SeBatchLogonRight)이 있어야 한다.
# 없으면 작업이 한 번도 실행되지 않는다 (이벤트 101/104, 오류 0x80070569, 마지막 결과 0x41303). 등록이 자동으로 주지 않으므로 직접 준다
$inf = Join-Path $env:TEMP "eduhub-rights-$PID.inf"; $db = Join-Path $env:TEMP "eduhub-rights-$PID.sdb"
try {
    secedit /export /cfg $inf /areas USER_RIGHTS | Out-Null
    $line = Select-String -Path $inf -Pattern '^SeBatchLogonRight\s*=' | Select-Object -First 1
    $current = if ($line) { ($line.Line -split '=', 2)[1].Trim() } else { '' }
    if ($current -notmatch [regex]::Escape("*$userSid")) {
        $value = if ($current) { "$current,*$userSid" } else { "*$userSid" }
        Set-Content -Path $inf -Encoding Unicode -Value "[Unicode]`r`nUnicode=yes`r`n[Version]`r`nsignature=`"`$CHICAGO`$`"`r`nRevision=1`r`n[Privilege Rights]`r`nSeBatchLogonRight = $value"
        secedit /configure /db $db /cfg $inf /areas USER_RIGHTS | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "secedit로 '일괄 작업으로 로그온' 권한을 주지 못했습니다 (exit $LASTEXITCODE)" }
        Write-Host "$($cred.UserName)에 '일괄 작업으로 로그온' 권한을 주었습니다"
    }
} finally { Remove-Item $inf, $db, ($db -replace '\.sdb$', '.jfm') -ErrorAction SilentlyContinue }

# 실행 계정(러너, 비관리자)이 배포 때 이 작업을 멈추고 켤 수 있게 작업 보안 설명자에 읽기·실행 권한을 준다.
# GRGX로 쓰면 FR(읽기)만 남아 시작이 거부되므로 FRFX로 쓴다. 기존 ACE는 바꿔 끼운다
# (-Force 재등록하면 보안 설명자가 초기화되므로 등록할 때마다 다시 넣는다)
$sched = New-Object -ComObject Schedule.Service; $sched.Connect()
$taskObj = $sched.GetFolder('\').GetTask($TaskName)
$sddl = $taskObj.GetSecurityDescriptor(4) -replace "\(A;[^;]*;[^;]*;;;$([regex]::Escape($userSid))\)", ''   # DACL만
$taskObj.SetSecurityDescriptor($sddl + "(A;;FRFX;;;$userSid)", 0)
Write-Host "등록 완료: 작업 '$TaskName' → $JavaExe $argLine (작업 폴더 $Root). $($cred.UserName)에 시작·중지 권한"
Write-Host "처음 한 번은 jar가 없으므로 배포 스크립트(deploy-backend.ps1 -Jar ...)로 첫 버전을 배포하세요."
Write-Host ""
Write-Host "다음을 확인하세요 (이 스크립트는 실행하지 않습니다):"
Write-Host " (a) 러너 계정이 $Root 에 쓰기 권한이 있어야 합니다. 관리자 PowerShell에서 예:"
Write-Host "     icacls `"$Root`" /grant `"${User}:(OI)(CI)M`""
Write-Host " (b) '일괄 작업으로 로그온' 권한은 이 스크립트가 줍니다. 도메인 정책이 덮어쓰면 작업이 실행되지 않으니(이벤트 104, 0x80070569) IT에 문의하세요."
Write-Host " (c) 러너 계정으로 Stop-/Start-ScheduledTask가 되는지 Runner Check 또는 첫 배포에서 확인하세요."
