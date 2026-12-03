import { fireEvent, render, screen } from '@testing-library/react';
import { Link, MemoryRouter } from 'react-router-dom';
import { App } from './App';
import { routerFuture } from './routerFuture';
import { AuthProvider } from './auth/AuthContext';

// remote를 불러오지 못하는 경우(꺼져 있음). lazy는 실패를 캐시하므로 시나리오마다 다른 화면을 쓴다
jest.mock(
  'courseMfe/CourseListPage',
  () => ({
    get CourseListPage() {
      throw new Error('remote down');
    },
  }),
  { virtual: true },
);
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
        {renderSessionAction({ id: 1 }, {})}
      </section>
    ),
    CourseNotFound: () => <div role="alert">과정을 찾을 수 없습니다.</div>,
  }),
  { virtual: true },
);
jest.mock(
  'enrollmentMfe/EnrollButton',
  () => ({
    get EnrollButton() {
      throw new Error('remote down');
    },
    get SessionStatusChip() {
      throw new Error('remote down');
    },
  }),
  { virtual: true },
);
jest.mock('@eduhub/api-client', () => ({
  ...jest.requireActual('@eduhub/api-client'),
  authApi: { me: jest.fn(), login: jest.fn() },
}));

const renderAt = (path: string) =>
  render(
    <MemoryRouter initialEntries={[path]} future={routerFuture}>
      <AuthProvider>
        <Link to="/courses/3">상세로</Link>
        <App />
      </AuthProvider>
    </MemoryRouter>,
  );

beforeEach(() => jest.spyOn(console, 'error').mockImplementation(() => {}));
afterEach(() => jest.restoreAllMocks());

test('remote 화면을 불러오지 못하면 오류 안내를 보여 준다', async () => {
  renderAt('/');

  expect(await screen.findByRole('alert')).toHaveTextContent('화면을 불러오지 못했습니다. 새로고침해 주세요.');
});

test('enrollment 슬롯만 실패하면 상세는 보이고 슬롯 자리만 안내한다', async () => {
  renderAt('/courses/3');

  expect(await screen.findByRole('heading', { name: '상세 3' })).toBeInTheDocument();
  const alerts = await screen.findAllByRole('alert');
  expect(alerts.length).toBeGreaterThan(0);
  alerts.forEach((a) => expect(a).toHaveTextContent('신청 기능을 불러오지 못했습니다'));
  expect(screen.getByRole('heading', { name: '상세 3' })).toBeInTheDocument();
});

test('remote 하나가 실패해도 다른 주소로 이동하면 그 화면은 정상으로 보인다 (resetKey)', async () => {
  renderAt('/');
  expect(await screen.findByRole('alert')).toHaveTextContent('화면을 불러오지 못했습니다');

  fireEvent.click(screen.getByRole('link', { name: '상세로' }));

  expect(await screen.findByRole('heading', { name: '상세 3' })).toBeInTheDocument();
  expect(screen.queryByText('화면을 불러오지 못했습니다. 새로고침해 주세요.')).not.toBeInTheDocument();
});
