# EduHub 런북 (빌드·스테이징 배포·롤백)

AI 없이 사람이 그대로 따라 할 수 있게 쓴 문서다. 명령은 저장소의 실제 스크립트·워크플로 기준이다.
이 문서에는 비밀 값을 쓰지 않는다. 값은 **위치만** 적는다.

## 이 저장소의 스테이징 구성 (먼저 읽기)

- **스테이징 PC = 개발 PC 한 대** (Windows 10). 백엔드·화면·GitHub Actions 러너가 모두 여기서 돈다
- 폴더 `C:\eduhub-staging\`

  | 폴더 | 내용 |
  |---|---|
  | `backend\` | `current.jar`, `releases\`(보관된 jar), `config\application.properties`, `logs\eduhub.log`, `current.txt`·`previous.txt`·`broken.txt`, `deploy-history.log` |
  | `web\` | 화면 폴더: `shell`, `mfe\course`, `mfe\enrollment` (각각 `.prev`·`.broken` 이 생길 수 있다) |
  | `actions-runner\` | GitHub Actions 러너 (Windows 서비스) |
  | `admin\` | `credentials.txt` (관리자만) |

- 이 폴더는 **관리자·SYSTEM·러너 계정(`eduhub-runner`)만** 접근할 수 있다. 사람이 직접 보거나 고칠 때는 **관리자 PowerShell**이 필요하다 (시작 메뉴에서 PowerShell 우클릭 → 관리자 권한으로 실행)
- 백엔드는 작업 스케줄러 작업 `EduHubBackend`(계정 `eduhub-runner`)가 `java -jar current.jar --spring.profiles.active=staging`으로 띄운다. 주소 http://localhost:8080 (API·화면 모두)
- 워크플로 이름: **CI**, **Deploy Backend (Staging)**, **Deploy Frontend (Staging)**, **Runner Check**
- GitHub `staging` 환경: 필수 승인자 `yoojunghong`, 배포 브랜치 `main`만. Variables `BACKEND_ROOT`(`C:\eduhub-staging\backend`), `FRONTEND_WEB_ROOT`(`C:\eduhub-staging\web`), `APP_URL`(`http://localhost:8080`). **GitHub Secret은 쓰지 않는다**
- DB·JWT 값의 위치
  - 사용 중인 값: `C:\eduhub-staging\backend\config\application.properties` (관리자·SYSTEM·러너 계정만)
  - 원본: `C:\eduhub-staging\admin\credentials.txt` (관리자만)
  - 이 두 파일의 내용은 화면 공유·채팅·PR·이슈에 붙이지 않는다
- 저장소 경로(개발 PC): `B:\01. Web\eduhub` (아래 명령의 "저장소 폴더")

## 증상 → 어느 절

| 증상 | 절 |
|---|---|
| 내 PC에서 빌드·테스트가 안 된다 / CI가 빨갛다 | 1, 9 |
| main에 병합했는데 배포가 안 돈다 | 2·4, 9 |
| 배포 잡이 `Waiting for a runner…`에서 멈춘다 | 7, 9 |
| 백엔드 배포가 `되돌립니다`로 끝났다 (자동 복구) | 3, 9 |
| 백엔드 배포 후 API 오류·화면 오류, 직전 버전으로 돌리고 싶다 | 3 |
| 두 단계 이상 전 백엔드 버전으로 돌리고 싶다 | 3-B |
| 첫 배포가 실패했는데 백엔드가 계속 다시 켜졌다 꺼졌다 한다 | 3-D, 7 |
| 화면이 깨짐·로그인 불가·`remoteEntry.js` 오류 | 4 (②, ③) |
| 배포는 성공인데 화면이 그대로 | 4, 9 |
| 프론트 일부 앱만 안 나갔다 (연속 push) | 4-E |
| GitHub·러너가 안 되는데 급하게 고쳐야 한다 | 5 |
| 백엔드가 떠 있는지 모르겠다, 로그를 보고 싶다 | 6-A |
| 러너가 오프라인이다 | 6-B |
| DB·JWT 키가 유출된 것 같다 | 6-D |
| 포크 PR에서 "Approve and run" 버튼이 보인다 | 8 |
| 누가 무엇을 할 수 있나 | 8 |

---

## 1. 로컬 빌드·테스트

**언제**: PR을 올리기 전, CI가 실패했을 때 재현할 때.
**누가·어디서**: 개발자, 저장소 폴더, 일반 PowerShell(관리자 아님). Git Bash에서는 `./gradlew`로 써도 된다.

### 1-A. 백엔드 (Java 21, Gradle)

```powershell
# PowerShell
cd "B:\01. Web\eduhub\backend"
.\gradlew.bat test                                            # 테스트
.\gradlew.bat spotlessCheck test jacocoTestCoverageVerification   # CI와 같은 검사 (포맷 + 테스트 + 서비스 커버리지 70%)
.\gradlew.bat spotlessApply                                   # 포맷 검사에 걸렸을 때 자동 정리
```

DB 테스트는 Docker 없이 내장 PostgreSQL로 돈다 (설치할 것 없음).

로컬에서 직접 띄워 보기 (DB 설치 불필요, 내장 PostgreSQL + 샘플 데이터):

```powershell
# PowerShell
cd "B:\01. Web\eduhub\backend"
.\gradlew.bat bootTestRun      # 계정 E1001·E1002(사원), A0001(관리자), 비밀번호 dev-password
```

### 1-B. 프론트엔드 (Node 22, npm workspaces)

```powershell
# PowerShell
cd "B:\01. Web\eduhub\frontend"
npm ci
npm run typecheck
npm test
npm run build                 # CI의 확인용 빌드 (배포용이 아니다)
npm run build:deploy --workspace apps/course-mfe   # 배포용 빌드. 앱별로: apps/shell, apps/course-mfe, apps/enrollment-mfe
```

배포에는 **`build:deploy`만** 쓴다 (`npm run build` 결과는 개발용 localhost:3001·3002 주소가 들어 있다).
개발 서버: `npm run dev -w apps/shell`(3000), `-w apps/course-mfe`(3001), `-w apps/enrollment-mfe`(3002). 세 개를 띄우고 http://localhost:3000

**확인**: 명령이 `BUILD SUCCESSFUL` / 오류 없이 끝난다. 푸시하면 GitHub Actions의 **CI**(잡 `backend`, `frontend`)가 같은 검사를 한다.

**실패하면**
- `spotlessCheck` 실패 → `.\gradlew.bat spotlessApply` 후 다시
- `npm ci` 실패 → `package-lock.json`이 `package.json`과 어긋남. `npm install` 후 lock 파일을 커밋
- 커버리지 실패 → 기준을 낮추기 전에 부족한 서비스 클래스의 테스트를 보강

> **주의**: `bootTestRun`과 개발 서버의 백엔드는 **8080**을 쓴다. 이 PC에서는 스테이징 백엔드도 8080이다. 개발용 백엔드를 띄운 채로 배포하면 스테이징 백엔드가 못 뜬다 → **배포 전에 개발용 백엔드를 끈다** (자주 겪는 문제 9 참고).

---

## 2. 백엔드 스테이징 배포

**언제**: `backend/**`(또는 `scripts/deploy-backend.ps1`, 이 워크플로 파일)가 `main`에 병합될 때 자동으로 시작. 첫 배포나 다시 배포할 때는 수동 실행.
**누가**: 병합은 개발자, **승인은 승인자(`yoojunghong`)**. 배포 잡은 스테이징 PC의 러너(`eduhub-runner` 계정)가 실행한다.

### 2-A. 평소 배포 (자동)

| 순서 | 누가 | 할 일 | 확인 |
|---|---|---|---|
| 1 | 개발자 | PR을 CI 통과 후 `main`에 병합 | Actions에 **Deploy Backend (Staging)** 실행이 생긴다 |
| 2 | 파이프라인 | `build` 잡(GitHub 클라우드)이 `eduhub-<커밋 SHA 12자리>.jar` 생성 | `build` 초록 |
| 3 | 승인자 | 이 PC의 **개발용 백엔드(8080)를 끈다**. 실행 화면 → **Review deployments** → `staging` 체크 → **Approve and deploy** | 무엇이 나가는지 PR 목록 확인 |
| 4 | 파이프라인 | 스테이징 PC에서 `deploy-backend.ps1 -Jar … -Root C:\eduhub-staging\backend -HealthUrl …/api/health` → `Smoke test` | `deploy` 초록, 로그에 `OK /api/health`, `OK /api/v1/courses`, `Current version: <SHA12>` |

스크립트가 하는 일: 작업 `EduHubBackend` 멈춤 → `current.jar` 교체 → 작업 시작 → `/api/health`와 `/api/v1/courses`가 200이면 성공. 성공 기준은 이 둘이 모두 200이다.
설정 파일 `config\application.properties`는 GitHub Secret이 없으므로 **건드리지 않는다** (setup 스크립트가 만든 파일을 그대로 쓴다).

### 2-B. 수동 실행 (첫 배포 포함)

**첫 배포 순서**: **백엔드 먼저**, 그다음 프론트(`app=all`). 프론트 스모크 테스트가 백엔드를 필요로 한다.

1. GitHub → Actions → **Deploy Backend (Staging)** → **Run workflow** → Branch `main`, `rollback`·`version`은 **비워 둔다** → Run
2. 승인자가 **Review deployments**에서 승인

### 2-C. 사람이 직접 배포 (GitHub·러너가 안 될 때)

**누가·어디서**: 관리자 PowerShell, 저장소 폴더. jar는 먼저 만든다 (이름은 반드시 `eduhub-<버전>.jar`).

```powershell
# 관리자 PowerShell
cd "B:\01. Web\eduhub\backend"
.\gradlew.bat bootJar
$sha = (git rev-parse --short=12 HEAD)
$jar = Get-ChildItem build\libs\*.jar | Where-Object { $_.Name -notlike '*-plain.jar' } | Select-Object -First 1
Copy-Item $jar.FullName "$env:TEMP\eduhub-$sha.jar"

cd "B:\01. Web\eduhub"
.\scripts\deploy-backend.ps1 -Jar "$env:TEMP\eduhub-$sha.jar" -Root C:\eduhub-staging\backend
```

- `DB_URL`·`DB_USERNAME`·`DB_PASSWORD`·`EDUHUB_JWT_SECRET` 환경 변수를 **설정하지 않은 창**에서 실행한다 (일부만 있으면 스크립트가 중단한다. 넷이 모두 있으면 설정 파일을 덮어쓴다)
- `-Root`를 빼면 `run\backend`(로컬 연습용)로 간다. 스테이징에는 반드시 `-Root C:\eduhub-staging\backend`

**확인**

```powershell
# 관리자 PowerShell
Invoke-RestMethod http://localhost:8080/api/health
(Invoke-WebRequest -UseBasicParsing http://localhost:8080/api/v1/courses).StatusCode      # 200
Get-Content C:\eduhub-staging\backend\current.txt
Get-Content C:\eduhub-staging\backend\deploy-history.log -Tail 5      # "배포 완료: <버전> (이전: …)"
```

**실패하면**
- 스크립트가 `실패: … 로 되돌립니다`를 출력하고 이전 jar·이전 설정으로 **자동 복구**한다 (종료 코드 1). 복구된 뒤에도 `/api/health`가 200인지 위 확인 명령으로 본다
- 원인은 `C:\eduhub-staging\backend\logs\eduhub.log`의 `ERROR`
- **첫 배포**(이전 버전 없음)가 실패하면 복구할 대상이 없어 멈춘 상태로 남는다 → 3-D

---

## 3. 백엔드 롤백

**언제**: 배포가 성공(초록)했지만 API 오류·기능 장애가 확인됐을 때. (기동 실패·헬스 실패는 스크립트가 이미 자동 복구한다. 그 경우는 3-C)
**누가**: 승인자·당번. **어디서**: GitHub Actions 화면, 또는 스테이징 PC의 관리자 PowerShell.

> **롤백은 jar만 되돌린다. DB 스키마(Flyway 마이그레이션)는 되돌리지 않는다.** 이미 적용된 마이그레이션이 있으면 이전 jar가 그 스키마를 이해하지 못해 기동에 실패할 수 있다. 그래서 마이그레이션은 이전 버전과 호환되게 만든다 (먼저 컬럼·테이블을 **추가**해 배포하고, 이전 코드가 더 이상 안 쓰게 된 뒤에 다음 배포에서 **제거**하는 "확장 후 축소").

### 3-0. 롤백 전 반드시 현재 상태를 본다

```powershell
# 관리자 PowerShell
$b = 'C:\eduhub-staging\backend'
'current : ' + (Get-Content $b\current.txt -ErrorAction SilentlyContinue)     # 지금 서비스 중인 버전
'previous: ' + (Get-Content $b\previous.txt -ErrorAction SilentlyContinue)    # -Rollback이 돌아갈 버전 (없으면 롤백 불가)
'broken  : ' + (Get-Content $b\broken.txt -ErrorAction SilentlyContinue)      # 마지막으로 실패했거나 롤백된 버전
Get-Content $b\deploy-history.log -Tail 20                                    # 언제 무슨 일이 있었나
Get-ChildItem $b\releases | Sort-Object LastWriteTime -Descending | Select-Object Name, LastWriteTime   # 보관된 버전(최근 5개 + 현재·직전)
```

`deploy-history.log` 읽는 법 (한 줄이 한 번의 배포·복구)

| 줄 | 뜻 |
|---|---|
| `배포 완료: <버전> (이전: <버전>)` | 성공 |
| `배포 완료: <버전> (이전: <버전>) [롤백]` | 롤백으로 성공 |
| `실패: <버전> (…). <이전> 로 되돌립니다` | 새 버전이 실패해 자동 복구 시도 |
| `되돌린 … 도 응답하지 않습니다` / `되돌리기 실패` | 자동 복구도 실패 → 3-C |

**함정**: 자동 복구가 일어난 뒤에는 `current.txt`가 이미 **이전 버전**이다. 그 상태에서 `-Rollback`을 하면 `previous.txt`의 버전, 즉 **그보다 한 단계 더 전**으로 간다. 반드시 위 파일을 보고 어디로 가는지 확인한 뒤 실행한다.

### 3-A. 직전 버전으로 (한 단계)

방법 1 (GitHub, 권장): Actions → **Deploy Backend (Staging)** → **Run workflow** → `rollback` ✔, `version` 비움 → Run → 승인자 승인. 빌드는 건너뛰고 스테이징 PC의 보관본으로 되돌린다.

방법 2 (스테이징 PC에서 직접):

```powershell
# 관리자 PowerShell
cd "B:\01. Web\eduhub"
.\scripts\deploy-backend.ps1 -Root C:\eduhub-staging\backend -Rollback
```

### 3-B. 특정 버전으로 (두 단계 이상 전, 또는 롤백 후 원래 버전으로 복귀)

버전은 `deploy-history.log`의 `<버전>`(커밋 SHA 앞 12자리). `releases\eduhub-<버전>.jar`가 있어야 한다.

방법 1 (GitHub): **Run workflow** → `rollback` 해제, `version`에 12자리 입력. (둘을 같이 주지 않는다)

방법 2 (직접):

```powershell
# 관리자 PowerShell
cd "B:\01. Web\eduhub"
Get-ChildItem C:\eduhub-staging\backend\releases          # 갈 수 있는 버전 확인
.\scripts\deploy-backend.ps1 -Root C:\eduhub-staging\backend -Version <버전 12자리>
```

보관본이 없으면(`보관된 버전이 없습니다`) 그 커밋을 다시 빌드해야 한다 → 5절 수동 핫픽스 또는 revert PR.

### 3-C. 자동 복구도 실패했을 때

```powershell
# 관리자 PowerShell
Get-ScheduledTask -TaskName EduHubBackend | Select-Object TaskName, State
Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue | Select-Object LocalPort, OwningProcess
Get-Content C:\eduhub-staging\backend\logs\eduhub.log -Tail 50
```

8080을 다른 프로세스(개발용 백엔드)가 잡고 있으면 끈 뒤, 3-B로 마지막으로 정상이었던 버전을 다시 배포한다.

### 3-D. 첫 배포가 실패했을 때 (복구할 이전 버전이 없음)

스크립트는 멈춘 상태로 두지만, 작업 스케줄러의 **재시작 정책(1분 간격 3번)** 이 깨진 jar를 다시 켤 수 있다. 확인하고 멈춘다.

```powershell
# 관리자 PowerShell
Stop-ScheduledTask -TaskName EduHubBackend
Disable-ScheduledTask -TaskName EduHubBackend     # 재부팅해도 안 켜지게 (원인 조사 중에만)
# 원인을 고친 뒤: 반드시 다시 사용으로 돌려놓고 배포한다 (Disable 상태에서는 배포 스크립트가 작업을 시작하지 못할 수 있다)
Enable-ScheduledTask -TaskName EduHubBackend
```

### 확인

```powershell
# 관리자 PowerShell
Invoke-RestMethod http://localhost:8080/api/health                                   # status: UP
(Invoke-WebRequest -UseBasicParsing http://localhost:8080/api/v1/courses).StatusCode # 200
Get-Content C:\eduhub-staging\backend\current.txt
Get-Content C:\eduhub-staging\backend\deploy-history.log -Tail 3                     # [롤백] 표시
```

**실패하면**: `-Rollback`이 `되돌릴 이전 버전이 없습니다 (롤백은 한 단계만…)`로 끝나면 `previous.txt`가 없는 상태다(이미 한 번 롤백했거나 첫 배포). 3-B(`-Version`)를 쓴다. 롤백도 실패하면 스크립트가 직전 버전으로 되돌리려 시도하므로 3-C 순서로 확인한다.

### 롤백 후 반드시

1. **`main`에는 아직 문제 코드가 있다.** `backend/**`를 바꾸는 다음 병합이 문제 코드를 **다시 배포**한다. 바로 `git revert` PR 또는 수정 PR을 만들고, 그때까지 백엔드 변경 PR 병합을 미룬다. 급하면 Actions → **Deploy Backend (Staging)** → ⋯ → **Disable workflow**, 끝나면 **Enable workflow**
2. DB 마이그레이션이 포함된 배포였다면 이전 jar가 정상 기동했는지(헬스 200) 확인하고, 스키마가 어긋났으면 호환되는 마이그레이션을 새 PR로 추가한다 (이미 적용된 마이그레이션 파일은 고치지 않는다)
3. 롤백한 버전(`broken.txt`)은 **다음 롤백·배포 때 덮어써진다.** 원인 조사에 필요한 jar는 `releases\`에서 다른 이름으로 복사해 둔다
4. 기록: 언제·무엇을·왜 되돌렸는지 PR 또는 `docs/`에 한 줄

---

## 4. 프론트엔드(화면 폴더) 배포와 롤백

화면은 앱 셋이다: `shell`(→ `web\shell`), `course-mfe`(→ `web\mfe\course`), `enrollment-mfe`(→ `web\mfe\enrollment`). 백엔드가 `C:\eduhub-staging\web`를 서비스한다.

### ① 평소 배포 (자동)

| 순서 | 누가 | 할 일 | 확인 |
|---|---|---|---|
| 1 | 개발자 | `frontend/**` 변경 PR을 리뷰·CI 통과 후 `main`에 병합 | CI 통과 |
| 2 | 파이프라인 | `changes` → 바뀐 앱만 `build` (api-client·루트 `package.json`·lock·tsconfig가 바뀌면 셋 모두) | `changes` 잡 로그의 `apps=[…]`가 바꾼 앱과 같은가 |
| 3 | 승인자 | **Review deployments**에서 승인. 승인 전에 `apps=[…]`를 한 번 더 본다 | 무엇이 나가는지 PR 목록 |
| 4 | 파이프라인 | 스테이징 PC에서 remote 먼저, shell 마지막으로 앱마다 교체 → 스모크 테스트 | `deploy` 초록, 로그에 `배포 완료: <앱> -> …`, `OK /`, `OK /courses`, `OK /mfe/course/remoteEntry.js`, `OK /mfe/enrollment/remoteEntry.js`, `OK /api/v1/courses` |
| 5 | 승인자 | 브라우저에서 http://localhost:8080 을 **강력 새로고침**(Ctrl+F5) 후 바꾼 화면, 로그인, 과정 목록 확인 | 화면 정상 |

수동 실행: Actions → **Deploy Frontend (Staging)** → **Run workflow** → `app`(`all`, `shell`, `course-mfe`, `enrollment-mfe`), `rollback` 해제.
**첫 배포는 백엔드를 먼저 배포한 뒤 `app=all`.** 백엔드가 없으면 스모크 테스트가 `backend is not running - deploy backend first`로 실패한다.

### ② 언제 되돌리나 (판단은 승인자·당번. 고쳐서 다시 배포할 수 있으면 그쪽이 먼저)

| 상황 | 조치 |
|---|---|
| `deploy` 잡의 **스모크 테스트 실패** | 이미 파일이 교체된 상태. **바로 롤백**(③-A) 후 원인 조사 |
| 화면이 깨짐, 로그인·신청이 안 됨, 콘솔에 `remoteEntry.js` 로드 오류 | 롤백(③-A) |
| 일부 문구·스타일 문제 등 기능에 영향이 없음 | 롤백하지 않고 수정 PR로 다시 배포 |

### ③ 되돌리는 방법

**롤백 전 확인 (필수)**: 되돌릴 앱 **모두**에 `.prev`가 있는지 본다. 하나라도 없으면 워크플로는 `no previous version to restore for: …. Nothing was changed.`로 실패하고 아무것도 바꾸지 않는다.

```powershell
# 관리자 PowerShell
$w = 'C:\eduhub-staging\web'
foreach ($d in 'shell', 'mfe\course', 'mfe\enrollment') {
  "{0,-16} prev={1}  broken={2}" -f $d, (Test-Path "$w\$d.prev"), (Test-Path "$w\$d.broken")
}
```

**대상 앱 정하기**: 롤백은 **그 배포에서 나간 앱만** 한다. 어떤 앱이 나갔는지는 그 실행의 `changes` 잡 로그 `apps=[…]`로 확인한다. 이번에 나가지 않은 앱을 되돌리면 **더 예전 버전**이 된다.

| 방법 | 언제 | 어떻게 |
|---|---|---|
| **A. 직전 버전으로** (가장 빠름) | 방금 배포한 것이 문제 | Actions → **Deploy Frontend (Staging)** → **Run workflow** → `app`: 문제 앱 하나, 또는 그 배포에서 셋이 모두 나갔으면 `all` (일부 앱만 나갔다면 `all`을 쓰지 말고 앱마다 따로 실행), `rollback` ✔ → 승인. `.prev`가 다시 서비스되고 문제 버전은 `.broken`으로 옮겨진다 |
| **B. 코드로 되돌리기** (근본 조치) | A를 이미 했거나 두 단계 이상 전으로 가야 함 | 문제 커밋을 `git revert`한 PR → 병합 → 평소 배포(①). **A를 했더라도 B는 꼭 한다** (④) |
| **C. 사람이 직접** | GitHub 장애, 러너 꺼짐, 승인자 부재 | 아래 명령 |

```powershell
# C-1. 직전 버전으로 (관리자 PowerShell, 저장소 폴더. 러너의 작업 폴더가 아니다)
cd "B:\01. Web\eduhub"
git pull
.\scripts\deploy-frontend.ps1 -App course-mfe -WebRoot C:\eduhub-staging\web -Rollback
# -App: shell | course-mfe | enrollment-mfe (앱마다 따로 실행. 나간 앱 모두에 대해)
```

```powershell
# C-2. 정상이던 커밋을 다시 빌드해서 배포 (두 단계 이상 전으로)
cd "B:\01. Web\eduhub"
git log --oneline -- frontend/apps/course-mfe          # 정상이던 커밋 찾기
git switch --detach <정상이던 커밋>
cd frontend
npm ci
npm run build:deploy --workspace apps/course-mfe
cd ..
# 관리자 PowerShell에서
.\scripts\deploy-frontend.ps1 -App course-mfe -WebRoot C:\eduhub-staging\web
git switch main
```

(`-Source`를 주지 않으면 `frontend\apps\<앱>\dist`를 쓴다.)

**롤백 스크립트가 남기는 폴더**

| 한 일 | 서비스 중 | `.prev` | `.broken` |
|---|---|---|---|
| v1 → v2 → v3 배포 | v3 | v2 | - |
| 롤백 (A 또는 C-1) | **v2** | - | v3 |
| 한 번 더 롤백 | v2 그대로, **"되돌릴 이전 버전이 없습니다"로 실패** | - | v3 |
| v4 배포 | v4 | v2 | v3 |
| 롤백 | v2 | - | **v4** (v3은 지워짐) |

- 롤백은 **한 단계만** 된다. 더 뒤로 가려면 B나 C-2
- `.broken`은 다음 롤백 때 덮어써진다. 조사에 필요하면 **바로 다른 이름으로 복사**해 둔다

**확인**: 브라우저에서 http://localhost:8080 강력 새로고침 후 화면·로그인·목록. 워크플로로 했다면 `deploy` 잡의 스모크 테스트 5줄이 `OK`.

**실패하면**: `되돌릴 이전 버전이 없습니다` → 이미 한 번 롤백했거나 첫 배포였다. B 또는 C-2. 스모크 테스트가 롤백 후에도 실패하면 백엔드가 떠 있는지(6-A)부터 본다.

### ④ 롤백한 뒤 반드시 할 일

1. **`main`에는 아직 문제 코드가 있다.** 그 앱을 고친 다른 PR이 병합되면 문제 코드가 **다시 배포**된다. 바로 B(revert PR) 또는 수정 PR을 만들고, 그때까지 그 앱을 건드리는 PR을 병합하지 않는다. 급하면 Actions → **Deploy Frontend (Staging)** → ⋯ → **Disable workflow**, 끝나면 **Enable workflow**
2. **공통 변경(api-client 등)이 들어간 배포를 되돌릴 때**는 그 배포에서 함께 나간 앱을 **모두** 되돌린다 (shell과 remote의 공유 코드가 어긋나지 않게)
3. **그 배포에 없던 앱은 되돌리지 않는다** (③ 대상 앱 정하기)
4. 기록: 언제·무엇을·왜 되돌렸는지 PR 또는 `docs/`에 한 줄

### ⑤ 일부 앱이 안 나갔을 때 (E)

연속으로 push하면 승인 대기 중이던 이전 run이 **취소**될 수 있고, 그 run이 담당하던 앱이 안 나갈 수 있다 (실행은 push 직전 커밋과의 비교로 앱을 고르기 때문). 누락이 의심되면 **Deploy Frontend (Staging)** → **Run workflow** → `app=all`, `rollback` 해제로 수동 실행한다.

---

## 5. 수동 핫픽스

**언제**: 장애를 빨리 고쳐야 하고, 평소 절차(PR → 병합 → 승인)를 기다릴 수 없지만 GitHub는 쓸 수 있을 때(5-A), 또는 GitHub·러너를 쓸 수 없을 때(5-B).
**원칙**: 먼저 롤백(3, 4절)으로 서비스를 살리고, 고치는 것은 그다음이다. `main`에 직접 커밋하지 않는다.

### 5-A. 평소 경로로 빠르게

```powershell
# PowerShell
cd "B:\01. Web\eduhub"
git switch main
git pull
git switch -c fix/<짧은-설명>
# 코드 수정 후
cd backend; .\gradlew.bat spotlessApply; .\gradlew.bat test; cd ..        # 백엔드 수정일 때
# cd frontend; npm test; npm run typecheck; cd ..                        # 프론트 수정일 때
git add <바꾼 파일>
git commit -m "fix(<영역>): <무엇을 고쳤나>"
git push -u origin fix/<짧은-설명>
```

PR을 만들고 CI(`backend`, `frontend`) 통과 → 병합 → 승인자가 **Review deployments** 승인 → 2절·4절의 확인.

### 5-B. GitHub·러너가 안 될 때 (스테이징 PC에서 직접)

1. 고친 코드로 로컬 빌드·테스트 (1절)
2. 백엔드: **2-C**의 명령으로 jar를 만들어 `deploy-backend.ps1 -Jar … -Root C:\eduhub-staging\backend`
3. 프론트: 4절 ③-C-2와 같은 순서로 `build:deploy` 후 `deploy-frontend.ps1 -App <앱> -WebRoot C:\eduhub-staging\web`
4. 확인 명령으로 헬스·화면 확인
5. **GitHub가 복구되면 같은 수정을 PR로 `main`에 반영한다.** 반영하지 않으면 다음 배포가 이 수정을 덮어쓴다

---

## 6. 스테이징 PC 관리

모두 **관리자 PowerShell**.

### 6-A. 백엔드 `EduHubBackend` 상태·로그

```powershell
# 관리자 PowerShell
Get-ScheduledTask -TaskName EduHubBackend | Select-Object TaskName, State            # Running = 실행 중, Ready = 등록됨·지금은 안 돎, Disabled = 사용 안 함
Get-ScheduledTaskInfo -TaskName EduHubBackend                                        # LastTaskResult가 0이 아니면 마지막 실행이 실패
Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue | Select-Object LocalPort, OwningProcess
Invoke-RestMethod http://localhost:8080/api/health                                   # status: UP
Get-Content C:\eduhub-staging\backend\logs\eduhub.log -Tail 30                       # 안 뜨면 ERROR 줄
```

| 하려는 것 | 명령 |
|---|---|
| 시작 | `Start-ScheduledTask -TaskName EduHubBackend` |
| 중지 (실행 중인 java도 종료) | `Stop-ScheduledTask -TaskName EduHubBackend` |
| 재시작 (설정 파일을 바꾼 뒤) | `Stop-ScheduledTask -TaskName EduHubBackend; Start-ScheduledTask -TaskName EduHubBackend` |
| 사용 안 함 / 다시 사용 | `Disable-ScheduledTask -TaskName EduHubBackend` / `Enable-ScheduledTask -TaskName EduHubBackend` |

- 작업은 PC가 켜질 때(`AtStartup`) 시작하고, 죽으면 1분 간격으로 3번 다시 시작한다. 그 뒤는 사람이 `Start-ScheduledTask`
- `current.jar`가 아직 없으면(첫 배포 전) 시작해도 곧바로 끝난다. 정상이다

### 6-B. 러너 서비스

```powershell
# 관리자 PowerShell
Get-Service 'actions.runner.*' | Select-Object Name, Status          # Running이어야 한다
Restart-Service (Get-Service 'actions.runner.*').Name                # 오프라인·멈춤일 때
Get-ChildItem C:\eduhub-staging\actions-runner\_diag | Sort-Object LastWriteTime -Descending | Select-Object -First 3   # 러너 로그
```

GitHub 쪽 확인: Settings → Actions → Runners에서 `Idle`이고 이름표 `eduhub-staging`이 있는가. 그리고 **Runner Check**(Actions → Runner Check → Run workflow)가 초록이면 러너 계정·java·작업 `EduHubBackend`가 모두 보인다는 뜻이다.
러너는 작업 스케줄러가 아니라 **Windows 서비스**이고, 백엔드는 작업 스케줄러다. 서로 다른 프로그램이다.

### 6-C. 준비 스크립트 `setup-staging-pc.ps1` 다시 실행

**언제**: PC를 새로 준비할 때, 러너·작업·권한이 깨졌을 때, 키를 교체할 때. 이미 된 단계는 건너뛰므로 여러 번 실행해도 된다.

```powershell
# 관리자 PowerShell
cd "B:\01. Web\eduhub"
powershell -ExecutionPolicy Bypass -File .\scripts\setup-staging-pc.ps1
```

선택 파라미터: `-Root`(기본 `C:\eduhub-staging`), `-RunnerUser`(기본 `eduhub-runner`), `-RepoUrl`, `-RunnerLabel`(기본 `eduhub-staging`), `-DbName`(기본 `eduhub_staging`).
하는 일: 폴더·권한, `credentials.txt`(없는 값만 생성), 러너 계정, PowerShell 실행 정책, PostgreSQL 16·DB·계정, `config\application.properties` **다시 쓰기**, 러너 설치·서비스 등록, `EduHubBackend` 작업 등록.
러너가 아직 없을 때만 GitHub의 **등록 토큰**(Settings → Actions → Runners → New self-hosted runner → Windows의 `--token` 값)을 붙여 넣으라고 묻는다.

- 이 스크립트는 `application.properties`를 매번 **통째로 다시 쓴다.** 그 파일을 손으로 고쳤다면 `credentials.txt` 값과 스크립트 형식으로 되돌아간다
- 러너를 다시 등록하려면 `C:\eduhub-staging\actions-runner`에서 `.\config.cmd remove --token <제거 토큰>` 후 이 스크립트를 다시 실행한다

### 6-D. 키 교체 (DB 비밀번호·JWT 키, 유출이 의심될 때)

```powershell
# 관리자 PowerShell
notepad C:\eduhub-staging\admin\credentials.txt
# 바꿀 값의 줄을 삭제하고 저장:
#   DB_PASSWORD=...             → DB 계정 비밀번호
#   EDUHUB_JWT_SECRET=...       → JWT 서명 키
#   RUNNER_ACCOUNT_PASSWORD=... → 러너 계정 비밀번호 (스크립트가 서비스에도 반영)
# (다른 줄은 그대로 둔다. 파일 내용을 화면·채팅에 붙이지 않는다)

cd "B:\01. Web\eduhub"
powershell -ExecutionPolicy Bypass -File .\scripts\setup-staging-pc.ps1    # 삭제한 값을 새로 생성하고 DB 계정·설정 파일에 반영

Stop-ScheduledTask -TaskName EduHubBackend
Start-ScheduledTask -TaskName EduHubBackend                               # 백엔드 재시작 (새 설정 적용)
```

**확인**: `Invoke-RestMethod http://localhost:8080/api/health`가 `UP`, 화면에서 다시 로그인된다.
**주의**: JWT 키를 바꾸면 **기존 로그인 토큰이 모두 무효**가 된다 (사용자는 다시 로그인).
**실패하면**: 백엔드가 안 뜨면 `eduhub.log`의 `ERROR` 확인. DB 로그인 실패면 설정 파일의 `DB_PASSWORD`와 DB 계정 비밀번호가 어긋난 것이므로 스크립트를 한 번 더 실행한다.
`credentials.txt` 자체가 유출됐다면 `POSTGRES_SUPERUSER_PASSWORD` 줄도 함께 삭제하면 안 된다 (스크립트가 기존 PostgreSQL의 관리자 비밀번호를 알아야 한다). 이 경우는 PostgreSQL 관리자 비밀번호를 직접 바꾼 뒤 `credentials.txt`의 그 줄 값을 맞춘다.

---

## 7. 작업 스케줄러·러너 문제가 의심될 때 (빠른 점검 순서)

1. `Get-Service 'actions.runner.*'` → Running인가 (6-B)
2. Actions → Runner Check 실행 → 초록인가
3. `Get-ScheduledTask -TaskName EduHubBackend` → 있는가, State
4. 8080을 다른 프로세스가 잡고 있지 않은가 (6-A의 `Get-NetTCPConnection`)
5. `eduhub.log` 마지막 50줄의 `ERROR`

---

## 8. 필요한 권한과 승인자

| 역할 | 누가 | 할 수 있는 일 |
|---|---|---|
| 개발자 | 팀원 | 브랜치·PR, 로컬 빌드·테스트(1절). `main`에는 직접 커밋하지 않는다 (필수 체크 `backend`, `frontend` 통과 후 병합) |
| 승인자 | `yoojunghong` | `staging` 환경의 **Review deployments** 승인. 배포·롤백 모두 승인이 필요하다. 배포 브랜치는 `main`만 |
| 관리자 | 스테이징 PC(개발 PC)의 Windows 관리자 | `C:\eduhub-staging\` 열람·수정, `credentials.txt` 열람, `setup-staging-pc.ps1` 실행, 키 교체 (모두 관리자 PowerShell) |
| 러너 계정 | `eduhub-runner` (비관리자, 로컬 계정) | 러너 서비스와 `EduHubBackend` 작업을 실행. `C:\eduhub-staging\`에 쓰기, 작업 시작·중지 권한 |
| GitHub 저장소 관리자 | 저장소 소유자 | Settings → Environments → `staging`(승인자·Variables), Settings → Actions → Runners·General |

**포크 PR 주의 (저장소가 Public)**
- Settings → Actions → General의 포크 PR 설정은 **"Require approval for all external contributors"** 로 유지한다
- 외부(포크) PR의 워크플로를 **"Approve and run"** 하기 전에 **Files changed에 `.github/` 변경이 없는지 반드시 확인**한다. 바뀐 워크플로가 이 PC의 러너(`runs-on: self-hosted`)에서 돌면 비밀 파일(`application.properties`, 러너 계정 권한 범위)을 읽을 수 있다. `.github/`가 바뀌어 있으면 **승인하지 않고** PR을 닫는다
- 배포 워크플로(`deploy-*.yml`)에는 `pull_request` 트리거를 넣지 않는다 (`push: main`과 `workflow_dispatch`만)

---

## 9. 자주 겪는 문제

| 증상 | 원인과 해결 |
|---|---|
| `spotlessCheck` 실패 | `cd backend; .\gradlew.bat spotlessApply` 후 커밋 |
| `npm ci` 실패 | `package-lock.json`이 커밋되지 않았거나 `package.json`과 어긋남. `npm install` 후 lock 파일 커밋 |
| 필수 상태 체크 목록에 잡 이름이 없음 | 그 잡이 한 번도 실행된 적 없음. PR로 한 번 실행한 뒤 다시 설정 (필수 체크 이름은 `backend`, `frontend`. `ci.yml`의 잡 이름을 바꾸지 않는다) |
| 커버리지 기준 때문에 계속 실패 | 기준을 낮추기 전에 부족한 서비스 클래스 확인. 테스트 보강은 별도 PR |
| 배포 잡이 승인 없이 실행됨 | 잡에 `environment: staging`이 빠졌거나 환경에 필수 승인자가 설정되지 않음. 즉시 Disable workflow 후 확인 |
| deploy 잡이 `Waiting for a runner…`에서 멈춤 | 러너가 꺼져 있거나 이름표가 다름 → 6-B (`Restart-Service`, Settings → Actions → Runners에서 상태와 `eduhub-staging` 이름표) |
| `백엔드가 멈추지 않습니다 (…8080을 쓰는지 확인)` | 작업 스케줄러가 아닌 다른 프로세스가 8080을 씀 (개발용 `bootTestRun`·IDE 실행). 그 프로세스를 끄고 다시 (6-A의 `Get-NetTCPConnection`으로 PID 확인) |
| `… 응답하지 않아 … 로 되돌립니다` / `실패: … 되돌립니다` | 새 버전 기동 실패. `C:\eduhub-staging\backend\logs\eduhub.log`의 `ERROR`. 흔한 원인: DB 접속 실패(`config\application.properties`의 DB 값), JWT 키가 UTF-8 32바이트 미만, 설정 파일 맨 앞에 BOM(스크립트는 BOM 없이 쓴다. 손으로 고쳤다면 BOM 없는 UTF-8로 저장), Flyway 마이그레이션 오류 |
| `설정 값이 일부만 넘어왔습니다` | `DB_URL`·`DB_USERNAME`·`DB_PASSWORD`·`EDUHUB_JWT_SECRET` 중 일부만 환경 변수에 있음. 수동 실행 창에서는 넷 모두 비운다 (GitHub Secret은 쓰지 않는다) |
| `staging variable BACKEND_ROOT is missing` / `APP_URL` / `FRONTEND_WEB_ROOT is not set` | Settings → Environments → `staging` → Variables에 `BACKEND_ROOT`, `APP_URL`, `FRONTEND_WEB_ROOT` 추가 (값은 위 구성 참고) |
| `…ps1 cannot be loaded because running scripts is disabled` | PowerShell 실행 정책. `setup-staging-pc.ps1`이 `RemoteSigned`로 맞춘다 (6-C). 수동 실행은 `powershell -ExecutionPolicy Bypass -File …` |
| `Stop-ScheduledTask`/`Start-ScheduledTask`가 `액세스가 거부되었습니다` | 러너 계정이 작업을 다룰 권한이 없음 → `setup-staging-pc.ps1`을 다시 실행(작업 권한 부여 단계 포함). 그래도 막히면 Runner Check 결과와 함께 보고 |
| 백엔드가 계속 켜졌다 꺼졌다 함 (첫 배포 실패 후) | 작업 재시작 정책(1분×3)이 깨진 jar를 다시 켬 → 3-D |
| (프론트) `backend is not running - deploy backend first` | 백엔드가 안 떠 있음. 백엔드 먼저 배포하거나 6-A로 상태 확인 |
| (프론트) `빌드 결과가 없습니다: …` / artifact 경로 오류 | build 잡의 결과물 이름(`frontend-<앱>`)과 deploy의 `pattern`·경로(`artifacts\frontend-<앱>`)를 로그에서 확인 |
| (프론트) 프론트를 고쳤는데 배포가 안 돎 | `frontend/**` 밖만 바뀌었거나, `changes`가 `apps=[]`를 냈음 → `changes` 잡 로그 확인. 필요하면 수동 실행 `app=all` |
| (프론트) 일부 앱만 나감 | 연속 push로 승인 대기 run이 취소됨 → 4절 ⑤ |
| (프론트) `되돌릴 이전 버전이 없습니다` / `no previous version to restore for` | 이미 한 번 롤백했거나 첫 배포. 롤백은 한 단계만 → 4절 ③-B(revert) 또는 C-2 |
| (프론트) 롤백했는데 며칠 뒤 같은 문제가 다시 배포됨 | `main`에 문제 코드가 남아 있었음 → 4절 ④-1, revert PR |
| (프론트) 롤백 후 다른 화면이 예전 모습으로 돌아감 | 그 배포에 없던 앱까지 되돌림 → 그 앱은 다시 배포(Run workflow, 그 앱, rollback 해제) |
| (프론트) 배포는 성공인데 화면이 그대로 | 백엔드가 다른 폴더를 서비스 중(`config\application.properties`의 `EDUHUB_WEB_ROOT`가 `C:/eduhub-staging/web`가 아님), 또는 브라우저 캐시 → Ctrl+F5 |
| 백엔드 롤백이 `되돌릴 이전 버전이 없습니다` | 이미 한 번 롤백했거나 첫 배포 → 3-B (`-Version`) |
| 자동 복구 뒤 `-Rollback`을 했더니 예상보다 옛 버전이 됨 | 자동 복구 후 `current`가 이미 이전 버전이라 두 단계 전으로 간 것. 3-0의 파일 확인 후 3-B로 원하는 버전을 지정 |
| Claude가 워크플로 수정 때마다 승인을 묻는다 | 의도한 동작 (`ask` 규칙). 워크플로 변경은 매번 확인하는 것이 맞다 |
