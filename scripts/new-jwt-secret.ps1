# scripts/new-jwt-secret.ps1 - EDUHUB_JWT_SECRET 값(Base64, 디코드 결과 32바이트 이상)을 만든다
# 사용:
#   .\scripts\new-jwt-secret.ps1                         # 무작위 48바이트 (권장)
#   .\scripts\new-jwt-secret.ps1 -Text "원하는 문자열"     # 원하는 문자열을 UTF-8로 인코딩 (32바이트 이상)
#   .\scripts\new-jwt-secret.ps1 -Bytes 64                # 무작위 길이 바꾸기
# 화면에만 출력하고 파일에 저장하지 않는다. 결과 한 줄을 GitHub Environment secret에 넣는다 (Windows PowerShell 5.1 이상)
# 참고: JwtConfig는 값의 UTF-8 바이트 길이만 32 이상으로 검사한다(Base64 디코드 안 함). 디코드 32바이트 이상이면 Base64 길이가 44자 이상이라 통과한다
# 이 파일은 UTF-8 BOM으로 저장한다. 메시지는 영어로 쓴다 (콘솔·로그에서 깨지지 않게)
param(
    [string]$Text,
    [ValidateRange(32, 512)][int]$Bytes = 48
)
$ErrorActionPreference = 'Stop'

if ($PSBoundParameters.ContainsKey('Text')) {
    $raw = [System.Text.Encoding]::UTF8.GetBytes($Text)
    if ($raw.Length -lt 32) {
        throw "The text is $($raw.Length) bytes. It must be at least 32 bytes (e.g. 32+ ASCII characters)."
    }
    Write-Warning 'A human-chosen text is easier to guess than random bytes. Use it only for practice.'
} else {
    $raw = New-Object byte[] $Bytes
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($raw)                     # 암호학적으로 안전한 난수 (Get-Random은 쓰지 않는다)
    $rng.Dispose()
}

$secret = [Convert]::ToBase64String($raw)
$decoded = [Convert]::FromBase64String($secret).Length   # 디코드 길이 확인일 뿐이다 (현재 백엔드는 문자열의 UTF-8 길이만 검사)
Write-Host "Decoded length: $decoded bytes (must be >= 32)"
$secret                                       # 이 한 줄을 복사해 GitHub Environment secret에 넣는다
