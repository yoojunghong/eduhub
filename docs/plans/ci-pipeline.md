# 구현계획: GitHub Actions CI와 main 필수 체크 (7회차 따라하기 ① Step 1~5, NFR-05)

기준: 교재 7회차 Step 1~5. 브랜치 `chore/ci-pipeline` (베이스: `feature/fr-09-notification` — 1~6회차 병합 PR이 `main`에 merge commit으로 들어가면 그대로 `main` 위가 된다).
스테이징 배포(Step 6~8: 프로필·비밀, self-hosted runner, 승인 배포, 런북)는 **이 PR이 병합된 뒤 별도 계획**으로 한다.

## 교재와 다른 점 (실제 코드 기준)
| 교재 | 이 저장소 | 결정 |
|---|---|---|
| Testcontainers + 러너의 Docker | 내장 PostgreSQL(zonky, Docker 불필요) | ubuntu 러너에서 그대로 동작. Docker 설정 없음 |
| `npm run lint` | lint 스크립트·ESLint 없음 | **lint 대신 `npm run typecheck`**. ESLint 도입은 새 의존성·규칙 결정이 필요해 이번 범위 밖 |
| `npm test -- --ci` | 루트 `test`가 워크스페이스로 넘김 | `npm test` (GitHub 러너가 `CI=true`를 넣어 Jest가 CI 모드로 동작) |
| `npm run build` | 루트에 build 없음 | 루트 `package.json`에 `"build": "npm run build --workspaces --if-present"` 추가 (api-client는 build 없음 → 건너뜀) |
| JaCoCo 미설정 | 없음 | `jacoco` 플러그인 + 서비스 클래스 줄 커버리지 70% 검증 |

## 작업
| 작업 | 변경 파일 | 내용 | 완료 명령 |
|---|---|---|---|
| **C1 커버리지** | `backend/build.gradle.kts` | `plugins { jacoco }`, `jacocoTestReport`(XML·HTML), `jacocoTestCoverageVerification`: `element = "CLASS"`, `includes = listOf("com.example.eduhub.*Service")`, LINE ≥ 0.70. 먼저 현재 서비스 8개(LoginService, TokenService, CourseCommandService, CourseQueryService, EnrollmentService, MyEnrollmentQueryService, RosterService, NotificationService)의 커버리지를 측정해 보고. **70% 미만이 있으면 기준을 낮추지 말고 멈춰서 보고** (테스트 보강은 따로 결정) | `./gradlew spotlessCheck test jacocoTestCoverageVerification` |
| **C2 CI 워크플로** | `.github/workflows/ci.yml`(새), `frontend/package.json`(build 스크립트 한 줄) | `on: pull_request` + `push: branches [main]`, 최상단 `permissions: contents: read`, `concurrency: ci-${{ github.ref }}` 취소. 잡 이름 **`backend`**·**`frontend`**(필수 체크 이름이 됨). backend: `actions/checkout@v4`, `actions/setup-java@v4`(temurin 21), `gradle/actions/setup-gradle@v4`, `working-directory: backend`에서 `./gradlew spotlessCheck test jacocoTestCoverageVerification`, 실패해도 테스트·커버리지 리포트를 `actions/upload-artifact@v4`로 올림(`if: always()`). frontend: `actions/setup-node@v4`(node 22, npm 캐시, `cache-dependency-path: frontend/package-lock.json`), `npm ci` → `npm run typecheck` → `npm test` → `npm run build`. `-x test`·`continue-on-error` 금지, 시크릿 사용 없음 | 로컬에서 같은 명령 (`cd frontend && npm ci && npm run typecheck && npm test && npm run build`) |
| **C3 PR로 CI 확인 (메인)** | — | push → PR(`chore/ci-pipeline` → `main`, 병합 PR 뒤) → Actions 탭에 `CI` 실행, `backend`·`frontend` 초록 확인. 실패하면 실패 부분 로그만 보고 원인 수정 | GitHub 화면 |
| **C4 필수 체크 (사람)** | — | 교재 Step 5 방법 A(Ruleset `main-protection`): Active, 기본 브랜치, PR 필수(혼자면 승인 0), 필수 체크 `backend`·`frontend` + up to date, 강제 푸시·삭제 금지. 저장소가 Public이라 Free에서도 적용됨. 확인 R1~R4 | GitHub 화면 |

**외부 액션** (모두 공식, 메이저 버전 고정)
| 액션 | 버전 | 용도 |
|---|---|---|
| `actions/checkout` | v4 | 소스 받기 |
| `actions/setup-java` | v4 | JDK 21 (temurin) |
| `gradle/actions/setup-gradle` | v4 | Gradle 캐시 |
| `actions/setup-node` | v4 | Node 22, npm 캐시 |
| `actions/upload-artifact` | v4 | 테스트·커버리지 리포트 보관 |

**순서**: (사람) 1~6회차 병합 PR merge → C1 → C2 → reviewer → C3 → (사람) C4 → push·PR 링크
**위험 영역**: 커버리지 70% 미달 서비스(측정 먼저), ubuntu에서 내장 PG 바이너리·`Asia/Seoul` 시간대 차이(테스트는 앱 Clock 기준으로 맞춰 둠), 동시성 테스트가 2코어 러너에서 느려지는지(시간 제한 있는 테스트: 풀 고갈 10초), `gradlew` 실행 권한(100755 확인됨)
**사람 몫**: 병합 PR merge, PR 생성(이 PC에 `gh` 없음), Ruleset 설정
**규모**: 파일 3개(새 1·수정 2) → 소규모
