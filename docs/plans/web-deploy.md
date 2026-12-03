# 구현계획: 한 주소로 배포하기 (6회차 따라하기 ① Step 4)

기준: 교재 6회차 Step 4-2~4-6 (운영은 웹 서버, 실습은 Spring Boot 8080이 jar 밖 `run/web`을 서비스).
선행: `feature/mfe-split` (MFE 쪼개기). 브랜치 `chore/web-deploy`.
nginx(Step 4-7)는 선택이라 이번 범위에서 뺀다 (보안 프로그램·IT 허용이 필요한 사람 몫).

## 폴더 구성 (운영 웹 서버와 같음)
`run/web/shell/` (`/`, `/index.html`, `/assets/**`), `run/web/mfe/course/` (`/mfe/course/**`), `run/web/mfe/enrollment/` (`/mfe/enrollment/**`). `/api/**`는 같은 서버의 컨트롤러.

## 작업
| 작업 | 변경 파일 | 내용 | 완료 명령 |
|---|---|---|---|
| **W1 프론트 빌드 모드** | `frontend/apps/{shell,course-mfe,enrollment-mfe}/vite.config.ts`, 각 `package.json` | `build:deploy` = `tsc && vite build --mode deploy`. shell: deploy 모드면 remote entry를 `/mfe/course/remoteEntry.js`·`/mfe/enrollment/remoteEntry.js`(같은 origin), 아니면 지금처럼 localhost:3001·3002. remote: deploy 모드면 `base: '/mfe/course/'`·`'/mfe/enrollment/'`. 개발 서버·`build`·테스트 동작은 그대로. **최종 검토 경고 1 해소**: deploy 빌드 결과에 `localhost:300x`가 남지 않아야 한다 | 세 앱 `npm run build:deploy` 후 `dist`에서 `localhost:300` 검색 0건, `npm test` |
| **W2 백엔드 화면 서비스** | `backend/src/main/resources/application.yml`(`eduhub.web-root: ${EDUHUB_WEB_ROOT:../run/web}`), 테스트 설정(`src/test/resources/config/application-test.yml`)은 빈 값이 아니라 **임시 폴더로 테스트에서 지정**, 새 패키지 `…/web/{FrontendResourceConfig,SpaForwardController}.java`, `…/auth/config/SecurityConfig.java`(한 줄: `/api/`로 시작하지 않는 요청은 permitAll — API 규칙은 그대로), `backend/build.gradle.kts`(`processResources { exclude("static/**","public/**") }`) | 교재 4-4와 같은 규칙: 화면 주소(`/`, `/login`, `/courses/**`, `/my/**`, `/admin/**`)는 `forward:/index.html`, `index.html`·`remoteEntry.js`는 `no-cache`, `assets/`는 1년 `immutable`. web-root가 비면 두 빈 모두 비활성. 테스트(SpringBootTest+MockMvc, 임시 폴더에 가짜 shell·mfe 파일): `/`·`/courses/1` → index.html 200, `/mfe/course/remoteEntry.js` no-cache, `/assets/x-hash.js` immutable, 화면 파일은 토큰 없이 200, `/api/v1/me/enrollments`는 여전히 401, `/api/v1/admin/**`은 사원 403(기존 규칙 불변), web-root 빈 값이면 `/` 404·API 정상 | `./gradlew test spotlessCheck` |
| **W3 배포 스크립트** | `scripts/deploy-frontend.ps1`(교재 그대로: `.new`에 복사 → 이름 바꿔 교체, `.prev` 한 단계 보관, `-Rollback`), `scripts/deploy-frontend.sh`(macOS·Linux), 루트 `.gitignore`에 `run/` | PowerShell 5.1에서 동작(UTF-8 BOM, 메시지 한글이면 BOM 필수) | 스크립트로 세 앱 배포·롤백 실행 |
| **W4 확인 (메인)** | — | 개발 서버 대신 8080 하나로: N1 5회차 흐름, N2 `/courses/2` 새로고침, N3 모든 파일이 8080·`/mfe/…`, N4 캐시 헤더, N5 course-mfe만 다시 배포 → 백엔드 재시작 없이 반영, N6 롤백. (최종 검토 제안 1) 프로덕션 빌드에서 remote가 axios·api-client 사본을 받지 않는지, 비로그인 요청에 빈 `Bearer`가 없는지 | 브라우저 |

**순서**: W1 → W2 → W3 → W4 → critical-reviewer → push
**위험 영역**: SecurityConfig 변경(화면 경로 공개가 API 보호를 넓히지 않는지 — 테스트로 고정), `forward:` 대상 경로가 `/api`를 가로채지 않는지, Windows 경로(`Path.toUri()`).
**사람 몫**: 8080에 다른 세션이 띄운 백엔드가 이미 떠 있다. W4 전에 그 백엔드를 끄고 새 코드로 다시 띄워야 한다 (내가 프로세스를 끄는 것은 권한상 막혀 있음).
**규모**: 프론트 6파일 + 백엔드 6~7파일 + 스크립트 2 + gitignore, 여러 계층 → CLAUDE.md 절차 5로 승인 요청
