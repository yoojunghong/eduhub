# frontend/CLAUDE.md

npm workspaces. 화면은 Module Federation으로 나눈 세 앱과 공용 패키지 하나다 (React 18 + MUI, Vite).

- `apps/shell`(3000): host. 라우터·`Layout`·`auth/`(로그인, `AuthProvider`)·테마. 화면은 remote를 `React.lazy`로 불러온다 (Suspense + 오류 경계)
- `apps/course-mfe`(3001): remote. 과정 목록·상세·관리 화면
- `apps/enrollment-mfe`(3002): remote. 신청 버튼·내 신청 내역·회차 명단 화면
- `packages/api-client`: 생성 클라이언트 + 토큰·401 처리(`tokenStore`, `unauthorized`, `clients`) + 오류 문구(`apiError`, `errors`)

## 실행·테스트
- 개발 서버: `npm run dev -w apps/shell`(3000), `npm run dev -w apps/course-mfe`(3001), `npm run dev -w apps/enrollment-mfe`(3002). 화면 확인은 세 개를 모두 띄우고 http://localhost:3000. `/api`는 각 서버의 프록시로 8080에 전달
- 테스트·타입 검사: `npm test -w <워크스페이스>`, `npm run typecheck -w <워크스페이스>` (전체는 `frontend/`에서 `npm test`)
- API 클라이언트 재생성(백엔드 실행 중): `npm run generate:api`. `packages/api-client/src/generated`는 직접 고치지 않는다

## 경계 4가지
1. 공유 의존성: `react`·`react-dom`·`react-router-dom`·`@mui/material`·`@emotion/react`·`@eduhub/api-client`·`axios`는 세 앱 모두 `singleton`으로 공유한다. 설정과 버전을 세 앱이 똑같이 맞춘다
2. 테마는 shell만: `ThemeProvider`·`createTheme`는 shell(`theme.ts`, `main.tsx`)에만 둔다. remote는 테마를 만들지 않는다
3. API는 api-client로만: 서버 호출·토큰·401 처리·오류 문구는 `@eduhub/api-client`만 쓴다 (`axios.create`나 `localhost:8080` 직접 사용 금지). `AuthProvider`·로그인 여부는 shell이 갖고 remote에는 prop(슬롯)으로 넘긴다
4. remote끼리 import 금지: course-mfe와 enrollment-mfe는 서로의 코드를 import하지 않는다. 필요한 연결은 shell이 슬롯(`renderSessionStatus`, `renderSessionAction`)으로 조립한다. shell의 remote 타입은 `apps/shell/src/remotes.d.ts`

## 배포 규칙
- `@eduhub/api-client`는 버전 구분 없이 singleton으로 공유되며 shell 것이 쓰인다. api-client(생성 코드 포함)가 바뀌면 shell과 remote를 함께 다시 빌드·배포한다
- 배포용 빌드는 `npm run build:deploy`만 쓴다 (`--mode deploy`: shell은 remote를 같은 origin의 `/mfe/course/`·`/mfe/enrollment/`에서 받고, remote는 `base`가 `/mfe/<앱>/`). `npm run build` 결과는 개발용 localhost:3001·3002 주소가 들어 있어 배포에 쓰지 않는다. 배포는 `scripts/deploy-frontend.ps1`·`.sh`

## 코딩 규칙
- UI는 MUI 컴포넌트를 쓴다
- 서버 데이터 조회는 커스텀 훅(`src/hooks/useXxx.ts`)으로 감싼다
- 화면 컴포넌트는 API를 직접 부르지 않고 훅만 쓴다
- 생성 클라이언트 인스턴스는 `packages/api-client/src/clients.ts`에서만 만든다
