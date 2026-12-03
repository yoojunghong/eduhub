import { Component, lazy, Suspense, type ErrorInfo, type ReactNode } from 'react';
import { Outlet, Route, Routes, useLocation, useParams } from 'react-router-dom';
import { Alert, CircularProgress, Typography } from '@mui/material';
import { LoginPage } from './auth/LoginPage';
import { RequireAuth } from './auth/RequireAuth';
import { useAuth } from './auth/AuthContext';

// 화면은 remote에서 불러온다. 이름 있는 export를 lazy의 default로 바꿔 쓴다
const CourseListPage = lazy(() => import('courseMfe/CourseListPage').then((m) => ({ default: m.CourseListPage })));
const CourseDetailPage = lazy(() => import('courseMfe/CourseDetailPage').then((m) => ({ default: m.CourseDetailPage })));
const CourseNotFound = lazy(() => import('courseMfe/CourseDetailPage').then((m) => ({ default: m.CourseNotFound })));
const CourseAdminPage = lazy(() => import('courseMfe/CourseAdminPage').then((m) => ({ default: m.CourseAdminPage })));
const CourseAdminDetailPage = lazy(() =>
  import('courseMfe/CourseAdminDetailPage').then((m) => ({ default: m.CourseAdminDetailPage })),
);
const EnrollButton = lazy(() => import('enrollmentMfe/EnrollButton').then((m) => ({ default: m.EnrollButton })));
const SessionStatusChip = lazy(() =>
  import('enrollmentMfe/EnrollButton').then((m) => ({ default: m.SessionStatusChip })),
);
const MyEnrollmentsPage = lazy(() =>
  import('enrollmentMfe/MyEnrollmentsPage').then((m) => ({ default: m.MyEnrollmentsPage })),
);
const RosterPage = lazy(() => import('enrollmentMfe/RosterPage').then((m) => ({ default: m.RosterPage })));

/**
 * remote를 불러오지 못했을 때 화면 전체가 아니라 그 자리만 안내한다.
 * React.lazy는 실패를 캐시하므로 같은 화면을 다시 렌더해도 복구되지 않는다 (새로고침 필요).
 * resetKey가 바뀌면(다른 주소로 이동) 경계만 풀어 다른 화면은 정상으로 보여 준다.
 */
class RemoteErrorBoundary extends Component<
  { children: ReactNode; fallback: ReactNode; resetKey?: string },
  { failed: boolean }
> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  componentDidCatch(error: unknown, info: ErrorInfo) {
    console.error('remote 화면을 불러오지 못했습니다', error, info.componentStack);
  }

  componentDidUpdate(prev: { resetKey?: string }) {
    if (this.state.failed && prev.resetKey !== this.props.resetKey) this.setState({ failed: false });
  }

  render() {
    return this.state.failed ? this.props.fallback : this.props.children;
  }
}

const loading = <CircularProgress aria-label="불러오는 중" />;

/** 오류 경계 + 불러오는 중 표시. 라우트 화면 전체를 감싼다. */
function Remote({ children }: { children: ReactNode }) {
  const { pathname } = useLocation();
  return (
    <RemoteErrorBoundary
      resetKey={pathname}
      fallback={<Alert severity="error">화면을 불러오지 못했습니다. 새로고침해 주세요.</Alert>}
    >
      <Suspense fallback={loading}>{children}</Suspense>
    </RemoteErrorBoundary>
  );
}

/** 슬롯(상태 칩·신청 칸)용 경계. enrollment-mfe만 꺼져도 상세 화면은 보이고 이 자리만 안내한다. */
function SlotRemote({ children }: { children: ReactNode }) {
  return (
    <RemoteErrorBoundary
      fallback={
        <Alert severity="warning" sx={{ py: 0 }}>
          신청 기능을 불러오지 못했습니다
        </Alert>
      }
    >
      <Suspense fallback={null}>{children}</Suspense>
    </RemoteErrorBoundary>
  );
}

/** 주소의 :id 를 양의 정수로 바꾼다. 아니면 undefined. */
function useIdParam() {
  const id = Number(useParams().id);
  return Number.isInteger(id) && id > 0 ? id : undefined;
}

/** /courses/:id 의 id를 숫자로 바꾼다. 숫자가 아니면 API를 부르지 않고 바로 안내한다. */
function CourseDetailRoute() {
  const id = useIdParam();
  const { user } = useAuth();
  if (id === undefined) return <CourseNotFound />;
  return (
    <CourseDetailPage
      key={id}
      id={id}
      renderSessionStatus={(s) => (
        <SlotRemote>
          <SessionStatusChip session={s} />
        </SlotRemote>
      )}
      renderSessionAction={(s, ctx) => (
        <SlotRemote>
          <EnrollButton session={s} loggedIn={!!user} {...ctx} />
        </SlotRemote>
      )}
    />
  );
}

function CourseAdminDetailRoute() {
  const id = useIdParam();
  if (id === undefined) return <CourseNotFound />;
  return <CourseAdminDetailPage key={id} id={id} />;
}

function RosterRoute() {
  const id = useIdParam();
  if (id === undefined) return <CourseNotFound />;
  return <RosterPage key={id} sessionId={id} />;
}

export function App() {
  return (
    <Routes>
      {/* 모든 화면을 오류 경계 + Suspense 안에서 연다 (remote를 못 불러오면 그 자리만 안내) */}
      <Route
        element={
          <Remote>
            <Outlet />
          </Remote>
        }
      >
        <Route
          path="/"
          element={
            <>
              <Typography variant="h4" component="h1" gutterBottom>
                교육과정
              </Typography>
              {/* 바깥 Remote의 Suspense는 화면 전체를 스피너로 바꾸므로, 제목은 보이게 목록만 안쪽 Suspense로 감싼다 (오류는 바깥 경계가 받는다) */}
              <Suspense fallback={loading}>
                <CourseListPage />
              </Suspense>
            </>
          }
        />
        <Route path="/courses/:id" element={<CourseDetailRoute />} />
        <Route path="/login" element={<LoginPage />} />
        <Route
          path="/my/enrollments"
          element={
            <RequireAuth>
              <MyEnrollmentsPage />
            </RequireAuth>
          }
        />
        <Route
          path="/admin"
          element={
            <RequireAuth admin>
              <CourseAdminPage />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/courses/:id"
          element={
            <RequireAuth admin>
              <CourseAdminDetailRoute />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/sessions/:id/roster"
          element={
            <RequireAuth admin>
              <RosterRoute />
            </RequireAuth>
          }
        />
        <Route path="*" element={<CourseNotFound />} />
      </Route>
    </Routes>
  );
}
