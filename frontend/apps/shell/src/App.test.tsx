import { render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { App } from './App';
import { routerFuture } from './routerFuture';
import { AuthProvider } from './auth/AuthContext';
import { authApi, tokenStore } from '@eduhub/api-client';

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
        {renderSessionStatus({ id: 1 })}
        {renderSessionAction({ id: 1 }, { courseClosed: false, busy: false })}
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
    EnrollButton: ({ loggedIn }: { loggedIn: boolean }) => <button>신청 {String(loggedIn)}</button>,
    SessionStatusChip: () => <span>상태 칩</span>,
  }),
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
});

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
