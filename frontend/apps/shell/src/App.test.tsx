import { render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { App } from './App';
import { routerFuture } from './routerFuture';
import { AuthProvider } from './auth/AuthContext';
import { authApi, tokenStore } from '@eduhub/api-client';

const mockSession = { id: 1, title: '1회차' };
const mockCtx = {
  courseClosed: true,
  busy: true,
  onBusyChange: jest.fn(),
  onResult: jest.fn(),
  onEnrolled: jest.fn(),
};
const mockEnrollProps = jest.fn();
const mockChipProps = jest.fn();

// remote 화면은 대역으로 바꾼다. 실제 remote 없이 shell의 라우팅·조립만 검증한다
jest.mock(
  'courseMfe/CourseDetailPage',
  () => ({
    CourseDetailPage: ({
      id,
      renderSessionStatus,
      renderSessionAction,
    }: {
      id: number;
      renderSessionStatus: (s: object) => React.ReactNode;
      renderSessionAction: (s: object, ctx: object) => React.ReactNode;
    }) => (
      <section>
        <h1>상세 {id}</h1>
        {renderSessionStatus(mockSession)}
        {renderSessionAction(mockSession, mockCtx)}
      </section>
    ),
    CourseNotFound: () => <div role="alert">과정을 찾을 수 없습니다.</div>,
  }),
  { virtual: true },
);
jest.mock('courseMfe/CourseListPage', () => ({ CourseListPage: () => <p>목록 화면</p> }), { virtual: true });
jest.mock(
  'enrollmentMfe/EnrollButton',
  () => ({
    EnrollButton: (props: { loggedIn: boolean }) => {
      mockEnrollProps(props);
      return <button>신청 {String(props.loggedIn)}</button>;
    },
    SessionStatusChip: (props: object) => {
      mockChipProps(props);
      return <span>상태 칩</span>;
    },
  }),
  { virtual: true },
);
jest.mock('courseMfe/CourseAdminPage', () => ({ CourseAdminPage: () => <p>과정 관리 화면</p> }), { virtual: true });
jest.mock(
  'courseMfe/CourseAdminDetailPage',
  () => ({ CourseAdminDetailPage: ({ id }: { id: number }) => <p>관리 상세 {id}</p> }),
  { virtual: true },
);
jest.mock('enrollmentMfe/MyEnrollmentsPage', () => ({ MyEnrollmentsPage: () => <p>내 신청 화면</p> }), {
  virtual: true,
});
jest.mock(
  'enrollmentMfe/RosterPage',
  () => ({ RosterPage: ({ sessionId }: { sessionId: number }) => <p>명단 {sessionId}</p> }),
  { virtual: true },
);
jest.mock('@eduhub/api-client', () => ({
  ...jest.requireActual('@eduhub/api-client'),
  authApi: { me: jest.fn(), login: jest.fn() },
}));

const me = authApi.me as jest.Mock;

beforeEach(() => {
  localStorage.clear();
  me.mockReset();
  mockEnrollProps.mockClear();
  mockChipProps.mockClear();
});

const loginAs = (role: 'EMPLOYEE' | 'ADMIN') => {
  tokenStore.setToken('tok');
  me.mockResolvedValue({ data: { employeeNo: 'E1001', name: '홍길동', role } });
};

const renderAt = (path: string) =>
  render(
    <MemoryRouter initialEntries={[path]} future={routerFuture}>
      <AuthProvider>
        <App />
      </AuthProvider>
    </MemoryRouter>,
  );

test('홈은 "교육과정" 제목과 목록 화면을 연다', async () => {
  renderAt('/');

  expect(screen.getByRole('heading', { name: '교육과정' })).toBeInTheDocument();
  expect(await screen.findByText('목록 화면')).toBeInTheDocument();
});

test('/courses/:id 는 그 id로 상세 화면을 열고 슬롯에 신청 칸을 조립한다', async () => {
  renderAt('/courses/3');

  expect(await screen.findByRole('heading', { name: '상세 3' })).toBeInTheDocument();
  expect(screen.getByText('상태 칩')).toBeInTheDocument();
  expect(screen.getByRole('button', { name: '신청 false' })).toBeInTheDocument(); // 비로그인
});

test('id가 숫자가 아니면 상세 화면을 열지 않고 안내한다', async () => {
  renderAt('/courses/abc');

  expect(await screen.findByRole('alert')).toHaveTextContent('과정을 찾을 수 없습니다.');
  expect(screen.queryByRole('heading', { name: /상세/ })).not.toBeInTheDocument();
});

test('로그인 상태면 EnrollButton에 loggedIn=true를 넘긴다', async () => {
  tokenStore.setToken('tok');
  me.mockResolvedValue({ data: { employeeNo: 'E1001', name: '홍길동', role: 'EMPLOYEE' } });

  renderAt('/courses/3');

  expect(await screen.findByRole('button', { name: '신청 true' })).toBeInTheDocument();
});

test('슬롯 ctx를 EnrollButton에 그대로 넘기고, 상태 칩에는 session을 넘긴다', async () => {
  renderAt('/courses/3');

  await screen.findByRole('button', { name: /신청/ });
  expect(mockEnrollProps).toHaveBeenCalledWith(
    expect.objectContaining({
      session: mockSession,
      loggedIn: false,
      courseClosed: mockCtx.courseClosed,
      busy: mockCtx.busy,
      onBusyChange: mockCtx.onBusyChange,
      onResult: mockCtx.onResult,
      onEnrolled: mockCtx.onEnrolled,
    }),
  );
  expect(mockChipProps).toHaveBeenCalledWith({ session: mockSession });
});

test('/admin 은 관리자 로그인 상태에서 과정 관리 화면을 연다', async () => {
  loginAs('ADMIN');
  renderAt('/admin');

  expect(await screen.findByText('과정 관리 화면')).toBeInTheDocument();
});

test('/admin/courses/:id 는 그 id로 관리 상세 화면을 연다', async () => {
  loginAs('ADMIN');
  renderAt('/admin/courses/7');

  expect(await screen.findByText('관리 상세 7')).toBeInTheDocument();
});

test('/my/enrollments 는 로그인 상태에서 내 신청 화면을 연다', async () => {
  loginAs('EMPLOYEE');
  renderAt('/my/enrollments');

  expect(await screen.findByText('내 신청 화면')).toBeInTheDocument();
});

test('/admin/sessions/:id/roster 는 그 id를 sessionId로 명단 화면을 연다', async () => {
  loginAs('ADMIN');
  renderAt('/admin/sessions/25/roster');

  expect(await screen.findByText('명단 25')).toBeInTheDocument();
});
