# 구현계획: 하나의 앱을 shell + course-mfe + enrollment-mfe로 쪼개기 (6회차 따라하기 ①)

기준: 교재 6회차 1-2(경계 4가지), 1-5(쪼갤 때 바뀌는 다섯 가지), 따라하기 ① Step 1~3.
**기능은 바꾸지 않고 구조만 바꾼다.** 화면 문구·라우트 주소·동작은 5회차 앱(`apps/course-mfe` 하나, 3000)과 같아야 한다.

교재와 다른 점(실제 코드 기준으로 조정): 테스트는 Vitest가 아니라 **Jest**(그대로 유지), Vite 6.4·React Router 6.30 유지,
라우트는 5회차 실제 주소(`/`, `/courses/:id`, `/login`, `/my/enrollments`, `/admin`, `/admin/courses/:id`, `/admin/sessions/:id/roster`) 유지,
토큰 처리는 교재의 `http.ts` 하나가 아니라 `tokenStore`·`unauthorized`·`clients` 세 파일, 오류 문구(`apiError`·`errors`)는 세 앱이 함께 쓴다.

Module Federation: `@module-federation/vite` **1.25.2** (peer: vite ^5~^8 → 현재 vite 6.4.5 그대로). `@originjs/vite-plugin-federation`·Webpack 설정 금지.

## 1. 무엇이 어디로 가나 (사람이 정한 이동표, `git mv`)

| 지금 (`apps/course-mfe/src/`) | 옮길 곳 | 바뀌는 것 |
|---|---|---|
| `api/tokenStore.ts`(+test), `api/unauthorized.ts`(+test), `api/clients.ts` | `packages/api-client/src/` 같은 이름 | import 경로만. `index.ts`가 생성 코드와 함께 내보낸다 (① 토큰 처리 한 벌) |
| `api/apiError.ts`(+test), `api/errors.ts` | `packages/api-client/src/` | 세 앱이 같은 오류 문구를 쓰므로 패키지로 (손으로 쓴 파일, `generated/` 밖) |
| `auth/AuthContext.tsx`, `RequireAuth.tsx`, `LoginPage.tsx`, `devMode.ts`, `auth.test.tsx` | `apps/shell/src/auth/` | import를 `@eduhub/api-client`로 |
| `main.tsx`, `App.tsx`(+test), `Layout.tsx`(+test), `routerFuture.ts` | `apps/shell/src/` | `App.tsx`: 화면 import → remote `React.lazy` + Suspense + 오류 경계 (④). `main.tsx`만 `BrowserRouter`·`CssBaseline`(⑤) |
| `pages/`, `hooks/` | 그대로 (`apps/course-mfe`) | `CourseDetailPage`: `EnrollButton`·`SessionStatusChip` 직접 import 제거 → **슬롯 2개**(③) |
| `enrollment/EnrollButton.tsx` | `apps/enrollment-mfe/src/components/` | `useAuth()` 대신 prop `loggedIn`(shell이 넣어 줌) (②) |
| `enrollment/MyEnrollmentsPage.tsx`(+test), `RosterPage.tsx`(+test), `enrollment/hooks/*`(+test) | `apps/enrollment-mfe/src/pages/`, `src/hooks/` | import 경로만 |
| `setupTests.ts`, `routerFuture.ts` | 세 앱 모두에 복사 | 테스트 설정·라우터 옵션은 앱마다 필요 |

## 2. 결정 사항

- **노출 모듈(exposes)**
  - `courseMfe`(3001): `./CourseListPage`, `./CourseDetailPage`(CourseDetailPage·CourseNotFound), `./CourseAdminPage`, `./CourseAdminDetailPage`
  - `enrollmentMfe`(3002): `./EnrollButton`(EnrollButton·SessionStatusChip), `./MyEnrollmentsPage`, `./RosterPage`
  - 모두 이름 있는 export 유지. shell은 `lazy(() => import('x/Y').then((m) => ({ default: m.Y })))`
- **슬롯**: `CourseDetailPage`에 `renderSessionStatus?(session)`과 `renderSessionAction?(session, ctx)`. `ctx` = 지금 EnrollButton이 받는 `{ courseClosed, busy, onBusyChange, onResult, onEnrolled }`(신청 중 잠금·결과 안내 상태는 지금처럼 상세 화면이 가진다). `EnrollNotice` 타입은 course-mfe가 정의(슬롯 계약), enrollment-mfe는 같은 모양을 구조적으로 맞춘다 (remote끼리 import 금지). 슬롯이 없으면(단독 실행) 상태·신청 칸은 비운다
- **로그인 여부**: shell의 `renderSessionAction`이 `useAuth().user`로 `loggedIn`을 넘긴다 (토큰 저장소를 렌더 중에 직접 읽지 않아 로그인·로그아웃 즉시 반영)
- **shared(세 앱 동일, 모두 singleton)**: `react`·`react-dom`(requiredVersion `^18.0.0`), `react-router-dom`, `@mui/material`, `@emotion/react`, `@eduhub/api-client`, `axios`. 401 인터셉터는 생성 클라이언트가 쓰는 기본 axios에 등록하므로 axios도 한 벌이어야 한다
- **테마**: 지금 앱에 `ThemeProvider`가 없다(MUI 기본 테마). shell `main.tsx`에 `theme.ts` + `ThemeProvider`를 **shell에만** 추가한다 (색은 MUI 기본 primary 그대로 → 화면 변화 없음). remote는 테마를 만들지 않는다
- **포트**: shell 3000(지금과 같은 주소), course-mfe 3001, enrollment-mfe 3002. 세 앱 모두 `/api` 프록시(server·preview), `strictPort`. remote 주소는 개발 기본값으로 두고 배포용 주소는 Step 4(한 주소 배포)에서 정한다
- **remote 단독 실행**: 각 remote의 `main.tsx`는 `BrowserRouter` + 자기 화면만 (ThemeProvider·AuthProvider 없음)
- **테스트**: Jest 유지. api-client에 jest 설정 추가(tokenStore·unauthorized·apiError 테스트 이동). shell 테스트는 remote 모듈을 `jest.mock('courseMfe/…', …, { virtual: true })`로 대신한다
- **문서**: `frontend/CLAUDE.md`를 세 앱 구조와 경계 4가지(공유 의존성·테마·API 계약·모듈 경계)로 갱신. `.claude/launch.json`에 3001·3002 구성 추가

## 3. 작업

| 작업 | 범위 | 완료 명령 |
|---|---|---|
| **T1 공통 기반** (먼저, 혼자) | 위 이동표의 `git mv` 전부 + api-client(`index.ts`, jest 설정, package.json devDeps) + shell 전체(`package.json`, `vite.config.ts` host, `remotes.d.ts`, `index.html`, `tsconfig.json`, `jest.config.cjs`, App lazy·오류 경계, `theme.ts`) + `frontend/CLAUDE.md` + `launch.json`. course-mfe·enrollment-mfe 내부 코드는 손대지 않는다 (빌드가 깨진 채로 둔다) | `npm test -w packages/api-client -w apps/shell`, `npm run typecheck -w apps/shell`, `npm run build -w apps/shell` |
| **T2a course-mfe** (병렬, 워크트리) | `apps/course-mfe/**`만: vite federation remote(3001), import를 `@eduhub/api-client`로, `CourseDetailPage` 슬롯 2개(+test 수정), `main.tsx` 단독 실행용, package.json 정리 | `npm test -w apps/course-mfe`, `typecheck`, `build` |
| **T2b enrollment-mfe** (병렬, 워크트리) | `apps/enrollment-mfe/**`만: package.json(course-mfe와 같은 버전), vite federation remote(3002), tsconfig·jest·index.html·main.tsx, import 정리, `EnrollButton` `loggedIn` prop, EnrollButton 테스트(로그인 안내·신청·대기 N번·409 — 지금 CourseDetailPage.test에 있던 신청 시나리오를 옮김) | `npm test -w apps/enrollment-mfe`, `typecheck`, `build` |
| **T3 합치기·확인** (마지막, 메인) | 두 워크트리 브랜치 병합, `npm test`(전체), 세 앱 빌드, 개발 서버 3개 + 백엔드로 5회차 확인 흐름 + M1~M3(remoteEntry 로드, React·MUI 한 벌, course-mfe 끄면 오류 경계) | 브라우저 확인 |

**순서**: T1 커밋 → T2a·T2b 병렬(implementer 2개, 각자 워크트리) → 각각 reviewer → T3 → critical-reviewer → PR

**diff 검토 체크리스트**: 자기 폴더 밖 변경 없음 / shared가 세 앱 동일 / remote에 `ThemeProvider`·`AuthProvider`·shell import 없음 / course-mfe ↔ enrollment-mfe import 없음 / `localhost:8080` 직접 사용 없음(프록시 설정 제외) / `generated/` 수정 없음

**규모 안내**: 파일 이동 30여 개 + 새 설정 파일 15개 안팎, diff 1,000줄 안팎(대부분 이동) — CLAUDE.md 절차 5에 따라 개발자 승인 후 진행
