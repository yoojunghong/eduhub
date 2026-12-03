# 구현계획: 스테이징 배포 (7회차 따라하기 ① Step 6~8)

기준: 교재 7회차 Step 6(프로필·비밀), Step 7(self-hosted runner + 승인 배포 + 롤백), Step 8(런북).
브랜치 `chore/staging-deploy` (베이스 `main` a1daa98, CI·Ruleset 적용됨).
목표 화면: Actions 왼쪽에 **CI / Deploy Backend (Staging) / Deploy Frontend (Staging) / Runner Check** 네 워크플로가 보이고, 배포는 `staging` 승인 뒤 스테이징 PC에서 돈다.

## 0. 먼저 정할 것 — 저장소가 Public이다

교재(7-1 ②): **공개 저장소에는 self-hosted runner를 쓰지 않는다** (누구나 PR로 우리 PC에서 코드를 실행시킬 수 있다).
그런데 Private으로 바꾸면 개인 Free 요금제에서는 **Ruleset(main 보호)이 적용되지 않고**, Environment **필수 승인자**도 쓸 수 없을 수 있다.

| 안 | 내용 | 잃는 것 |
|---|---|---|
| **A. Public 유지 + 러너 보호** | 배포 워크플로는 `push: main`·`workflow_dispatch`만(`pull_request` 없음). Settings → Actions → General에서 **외부 기여자 PR 워크플로는 항상 승인 필요**. 러너는 전용 로컬 계정 `eduhub-runner`(관리자 아님), 러너 PC에 운영 비밀 없음 | 교재 권고와 다름. 포크 PR을 실수로 승인하면 그 PR의 워크플로가 러너에서 돌 수 있음 |
| B. Private 전환 | 교재 권고대로 | Ruleset 미적용(직접 push 가능), 필수 승인자 불가 시 배포를 수동 실행 전용으로 |
| C. 러너 미등록 | 워크플로는 만들고 deploy 잡이 `Waiting for a runner`까지 확인, 배포는 스크립트를 손으로 (교재 강사 노트의 대안) | 실제 자동 배포 화면은 못 봄 |

권장: **A** (토이 저장소, 사내 코드·비밀 없음, Ruleset과 승인 게이트를 그대로 유지). 개발자 결정 필요.

**A안의 남은 위험 (critical-reviewer, 2026-12-03)**: 스테이징 비밀이 PC 파일에 있으므로 이 러너에서 도는 **모든 잡**이 그 파일을 읽을 수 있다 (승인 게이트는 deploy 잡에만).
- 포크 PR을 "Approve and run" 하기 전에 `.github/` 변경 여부를 반드시 확인 (PR이 `runs-on`을 self-hosted로 바꿀 수 있다) → 런북에 명시
- 승인 실수 = 스테이징 DB 비밀번호·JWT 키 유출 → 런북의 키 교체 절차(credentials.txt 줄 삭제 → setup 재실행)
- `C:\eduhub-staging`은 관리자·SYSTEM·러너 계정만 접근 (setup 스크립트가 상속을 끊고 확인). 러너 재등록은 하지 않음: 이 PC의 다른 로컬 사용자는 소유자 계정뿐
- 외부 액션은 커밋 SHA로 고정 (deploy 워크플로)
- 롤백은 jar만. Flyway 마이그레이션은 이전 버전과 호환되게(확장 후 축소)

## 교재와 다른 점 (실제 코드 기준)
| 교재 | 이 저장소 | 결정 |
|---|---|---|
| `EDUHUB_JWT_SECRET` Base64 디코드 32바이트 이상 | `JwtConfig`는 **UTF-8 바이트 길이 32 이상**만 검사 | `new-jwt-secret.ps1`은 32바이트 난수를 Base64(44자)로 → 지금 검사 통과. 코드는 안 바꿈 |
| 루트 `.env.example` | 이미 있음(추적 중). 단 `.claude/settings.json`의 `Read(./.env.*)` deny가 Claude의 읽기·쓰기를 모두 막음 | staging 변수 이름(`DB_URL`·`DB_USERNAME`·`DB_PASSWORD`) 추가는 **개발자가 직접**. `application-prod.yml`도 같은 이유로 개발자가 staging.yml을 복사해 만든다 |
| Swagger·로그 | 교재 Step 6 체크리스트: 스테이징·운영은 API 문서 끔, 로그 INFO | staging·prod yml에 `springdoc.*.enabled: false`, `logging.level.root: INFO` |
| 스테이징 DB | 이 PC에 PostgreSQL 서비스 없음 (JDK 21은 있음) | 사람이 PostgreSQL 설치·DB/계정 생성 (H3) |
| 워크플로 이름 `Deploy backend` | 목표 화면이 `Deploy Backend (Staging)` | `name:`을 목표 화면에 맞춘다 |
| actionlint로 검사 | 이 PC에 없음 | 설치(다운로드)는 승인 받고. 거절 시 push 후 GitHub의 워크플로 문법 검사로 대신 |

## 작업 (Claude)

| 작업 | 변경 파일 | 내용 | 완료 확인 |
|---|---|---|---|
| **S1 프로필·비밀** (Step 6) | `backend/src/main/resources/application-staging.yml`, `application-prod.yml`(새), `.env.example`(새), `.claude/settings.json` | staging·prod: `spring.datasource.url/username/password`를 `${DB_URL}`·`${DB_USERNAME}`·`${DB_PASSWORD}` — **기본값 없음**(없으면 기동 실패), SQL 디버그 로그 없음. `.env.example`: 이름만, 값 비움. settings.json: `ask`에 `Edit(.github/workflows/**)`·`Write(.github/workflows/**)`, `deny`에 `Read(**/config/application.properties)` | `./gradlew test spotlessCheck` + staging 프로필을 변수 없이 실행하면 기동 실패(DB_URL) 한 번 확인 |
| **S2 스테이징 PC 도구** (7-1) | `scripts/new-jwt-secret.ps1`, `scripts/register-backend-task.ps1`, `.github/workflows/runner-check.yml`, `.github/actionlint.yaml` (모두 새) | JWT 비밀 생성(화면 출력만, 파일 저장 없음). 작업 스케줄러 `EduHubBackend` 등록(교재 7-1 ③ 그대로: 작업 폴더=Root, AtStartup, 1분×3 재시작, `-User` 러너 계정). Runner Check: `workflow_dispatch`만, `[self-hosted, windows, eduhub-staging]`에서 계정·java·실행 정책·폴더 확인. `.ps1`은 UTF-8 BOM | PowerShell 구문 검사(`[scriptblock]::Create`), 워크플로 문법 |
| **S3 백엔드 배포** (7-2) | `.github/workflows/deploy-backend.yml`, `scripts/deploy-backend.ps1`, `scripts/deploy-backend.sh` (새) | build 잡(ubuntu): `bootJar` → `eduhub-<SHA12>.jar` 결과물(30일). deploy 잡: self-hosted + `environment: staging`, 비밀은 `env:`로만, 스모크 `/api/health`·`/api/v1/courses`. 입력 `rollback`·`version`(빌드 없이). 스크립트: `releases\` 최근 5개(현재·직전은 보존), `current/previous/broken.txt`, `deploy-history.log`, `config\application.properties`를 **BOM 없이** 씀(비밀이 넘어올 때만), 작업 멈춤 → 교체 → 시작 → 헬스 실패 시 이전 jar·이전 설정으로 자동 복구, 롤백 한 단계. 비밀·설정 내용은 출력하지 않음. `concurrency` 취소 안 함, `permissions: contents: read` | 로컬에서 bash 판을 임시 폴더로 돌려 첫 배포 → 새 버전 → 깨진 jar 자동 복구 → 롤백 → 두 번째 롤백 거부 → `--version` (DB는 H3 뒤에, 없으면 내장 PG 대신 헬스 실패 경로만) 결과 표 |
| **S4 프론트 배포** (7-3) | `.github/workflows/deploy-frontend.yml`, `scripts/changed-frontend-apps.sh` (새) | changes(ubuntu) → 바뀐 앱 JSON, `packages/`·루트 `package.json`·lock 변경이면 셋 다, remote 먼저 shell 마지막. build(matrix): `npm ci` → 앱 test → `build:deploy` → `frontend-<앱>`. deploy: self-hosted + `staging`, 기존 `deploy-frontend.ps1 -WebRoot $FRONTEND_WEB_ROOT` (rollback이면 `-Rollback`), 스모크 `/`, `/courses`, remoteEntry 2개, `/api/v1/courses` | `changed-frontend-apps.sh`를 교재 9가지 경우로 실행한 결과 표 |
| **S5 런북** (Step 8) | `docs/runbook.md` (새) | 맨 앞 "증상 → 어느 절" 표. 절: 로컬 빌드·테스트 / 백엔드 스테이징 배포 / 백엔드 롤백(`-Rollback`·`-Version`, `deploy-history.log`) / 프론트 배포·롤백(7-4 ①~④) / 수동 핫픽스 / 권한·승인자 / 자주 겪는 문제(4-9). 명령은 셸 표시 코드 블록, 실제 경로, 비밀은 위치만 | 문서 검토 |

**외부 액션** (공식, 메이저 고정): `actions/checkout@v4`, `actions/setup-java@v4`, `gradle/actions/setup-gradle@v4`, `actions/setup-node@v4`, `actions/upload-artifact@v4`, `actions/download-artifact@v4`

## 변경 (2026-12-03, 개발자 요청: 사람 몫 최소화)
- H2의 staging **Secret은 쓰지 않는다**. `scripts/setup-staging-pc.ps1`(관리자 1회 실행)이 DB·JWT·러너 계정 비밀번호를 PC에서 무작위로 만들어
  `C:\eduhub-staging\admin\credentials.txt`(관리자만)와 `backend\config\application.properties`(관리자·SYSTEM·러너 계정만, BOM 없음)에 둔다.
  배포 스크립트는 Secret이 넘어오지 않으면 이 파일을 그대로 쓴다 (S3 설계 그대로)
- H3·H4는 같은 스크립트가 처리 (PostgreSQL 16 winget 설치, UTF8 DB, 로컬 계정 `eduhub-runner`, 실행 정책, 폴더 권한, 러너 zip SHA256 확인·서비스 등록, `EduHubBackend` 작업). 사람은 관리자 승인과 러너 등록 토큰 붙여 넣기만
- 결과: staging 환경(승인자·main만·Variable 3개) 설정, 러너 서비스 Running, **Runner Check 통과**(run 47050834451)

## 사람 몫 (스테이징 PC = 이 PC로 가정)

| # | 할 일 | 언제 |
|---|---|---|
| H1 | 0장 A/B/C 결정 → **A 승인(2026-12-03)**, 포크 PR "Require approval for all external contributors" 저장 완료. **러너 등록(H4) 전에 반드시 이 설정이 유지돼야 한다** | 완료 |
| H2 | Settings → Environments → `staging`: 필수 승인자 본인, Deployment branches `main`만. Secrets `DB_URL`·`DB_USERNAME`·`DB_PASSWORD`·`EDUHUB_JWT_SECRET`(S2 스크립트로 생성), Variables `BACKEND_ROOT=C:\eduhub-staging\backend`, `FRONTEND_WEB_ROOT=C:\eduhub-staging\web`, `APP_URL=http://localhost:8080` | S2 뒤 |
| H3 | PostgreSQL 16 설치, `eduhub_staging` DB·계정 생성 | S3 확인 전 |
| H4 | 관리자 PowerShell: 로컬 계정 `eduhub-runner` 생성, `Set-ExecutionPolicy RemoteSigned -Scope LocalMachine`, Settings → Actions → Runners → New runner(Windows)의 토큰으로 `config.cmd`(이름표 `eduhub-staging`, 서비스로, 계정 `eduhub-runner`), `register-backend-task.ps1` 실행. JDK 21이 **시스템 PATH**에 있어야 함. 이어서 `icacls C:\eduhub-staging /grant "eduhub-runner:(OI)(CI)M"`(러너 계정이 jar·설정을 바꿀 수 있게), 러너 계정으로 `Stop-/Start-ScheduledTask EduHubBackend`가 되는지 확인 | S2 병합 뒤 |
| H5 | Runner Check 수동 실행 → 초록 확인 | H4 뒤 |
| H6 | 배포 승인(Review deployments)과 확인 B1~B5, D1~D5, 런북 교대 확인 | 병합 뒤 |

주의: 이 PC에서 개발용 백엔드(8080)를 띄워 둔 채면 스테이징 백엔드가 못 뜬다 (4-9 "백엔드가 멈추지 않습니다"). 배포 확인 때는 개발 서버를 끈다.

## 순서
H1 결정 → S1 → reviewer → S2 → reviewer → (PR 1: 프로필·러너 도구 병합) → H2·H3·H4·H5 → S3 → reviewer → S4 → reviewer → critical-reviewer(워크플로·스크립트 보안: 주입, 비밀 노출, 승인 게이트) → S5 → (PR 2 병합) → H6

PR을 둘로 나누는 이유: 러너 설치(H4)에 `register-backend-task.ps1`과 Runner Check가 먼저 `main`에 있어야 하고, 배포 워크플로는 러너가 있어야 끝까지 확인된다.

## 위험 영역
- **승인 게이트 누락**: deploy 잡에 `environment: staging`이 빠지면 병합 즉시 배포 → reviewer가 반드시 확인
- **명령 주입·비밀 노출**: `run:` 안에 `${{ inputs.* }}`·`${{ secrets.* }}` 직접 금지(모두 `env:`), 스크립트가 설정 파일 내용을 출력하지 않음
- **BOM**: Windows PowerShell 5.1의 `Set-Content -Encoding UTF8`은 BOM을 붙여 첫 줄 `DB_URL`을 못 읽음 → `[IO.File]::WriteAllText`+`UTF8Encoding($false)`
- **권한**: 러너 계정이 `EduHubBackend`를 멈추고 시작할 수 있어야 함 → 작업을 러너 계정으로 등록(`-User`). 막히면 보고
- **자동 복구가 이전 설정까지 되돌리는지**: 잘못된 `DB_URL`로 배포 → 이전 jar·이전 properties로 복구(B5)
- **.gitignore**: `*.jar`·`*.log`는 이미 무시, `/run/` 무시. 새 `.env.example`만 예외 허용 확인

## 규모
새 파일 약 13개 + 수정 1개(settings.json), 백엔드 설정·스크립트·워크플로·문서 여러 계층 → CLAUDE.md 절차 5에 따라 이 계획으로 승인 요청.
