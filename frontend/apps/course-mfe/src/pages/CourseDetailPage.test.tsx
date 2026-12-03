import { fireEvent, render, screen, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import type { ReactNode } from 'react';
import type { SessionResponse } from '@eduhub/api-client';
import { routerFuture } from '../routerFuture';
import { useCourse } from '../hooks/useCourse';
import { CourseDetailPage, type SessionActionContext } from './CourseDetailPage';

// 화면 테스트는 훅을 mock한다. API 호출 방식은 useCourse.test.ts가 따로 검증한다
jest.mock('../hooks/useCourse');
const mockUseCourse = useCourse as jest.Mock;
const reload = jest.fn();

const openSession = (remainingSeats: number) => ({
  id: 10,
  startDate: '2026-12-01',
  place: '본관 301호',
  capacity: 20,
  remainingSeats,
  waitingCount: 0,
  waitlistLimit: 10,
  status: 'OPEN',
});

// 슬롯 대역: 받은 ctx를 기록하고, 테스트가 ctx를 호출할 수 있게 버튼을 그린다
let contexts: SessionActionContext[] = [];
const statusSlot = (s: SessionResponse) => <span>상태-{s.id}</span>;
const actionSlot = (s: SessionResponse, ctx: SessionActionContext): ReactNode => {
  contexts.push(ctx);
  return (
    <div>
      <span>{`액션-${s.id}-busy:${ctx.busy}-closed:${ctx.courseClosed}`}</span>
      <button onClick={() => ctx.onResult({ severity: 'success', message: '신청 완료' })}>결과 {s.id}</button>
      <button onClick={() => ctx.onBusyChange(true)}>잠금 {s.id}</button>
      <button onClick={ctx.onEnrolled}>완료 {s.id}</button>
    </div>
  );
};

beforeEach(() => {
  reload.mockReset();
  contexts = [];
});

const renderPage = (slots: Partial<Parameters<typeof CourseDetailPage>[0]> = {}) =>
  render(
    <MemoryRouter future={routerFuture}>
      <CourseDetailPage id={1} {...slots} />
    </MemoryRouter>,
  );

const course = (sessions: object[]) => ({
  data: { id: 1, title: 'Spring Boot 입문', category: 'BACKEND', description: '스프링 부트 기초', status: 'OPEN', sessions },
  loading: false,
  error: undefined,
  notFound: false,
});

test('슬롯에 회차와 ctx를 전달하고 상태·신청 칸에 그린다', () => {
  mockUseCourse.mockReturnValue({ ...course([openSession(5)]), reload });
  renderPage({ renderSessionStatus: statusSlot, renderSessionAction: actionSlot });

  const row = screen.getAllByRole('row')[1];
  expect(within(row).getByText('상태-10')).toBeInTheDocument();
  expect(within(row).getByText('액션-10-busy:false-closed:false')).toBeInTheDocument();
  expect(contexts[0]).toEqual({
    courseClosed: false,
    busy: false,
    onBusyChange: expect.any(Function),
    onResult: expect.any(Function),
    onEnrolled: expect.any(Function),
  });
});

test('슬롯이 없으면 상태·신청 칸은 비어 있다', () => {
  mockUseCourse.mockReturnValue({ ...course([openSession(5)]), reload });
  renderPage();

  const cells = within(screen.getAllByRole('row')[1]).getAllByRole('cell');
  expect(cells).toHaveLength(6);
  expect(cells[4]).toBeEmptyDOMElement();
  expect(cells[5]).toBeEmptyDOMElement();
});

test('ctx.onResult로 넘긴 안내를 Alert로 보여 주고 닫을 수 있다', () => {
  mockUseCourse.mockReturnValue({ ...course([openSession(5)]), reload });
  renderPage({ renderSessionAction: actionSlot });

  fireEvent.click(screen.getByRole('button', { name: '결과 10' }));
  expect(screen.getByRole('alert')).toHaveTextContent('신청 완료');

  fireEvent.click(screen.getByRole('button', { name: /close/i }));
  expect(screen.queryByRole('alert')).not.toBeInTheDocument();
});

test('onBusyChange(true)는 모든 행의 ctx.busy에 반영된다', () => {
  mockUseCourse.mockReturnValue({ ...course([openSession(5), { ...openSession(5), id: 11 }]), reload });
  renderPage({ renderSessionAction: actionSlot });

  fireEvent.click(screen.getByRole('button', { name: '잠금 10' }));

  expect(screen.getByText('액션-10-busy:true-closed:false')).toBeInTheDocument();
  expect(screen.getByText('액션-11-busy:true-closed:false')).toBeInTheDocument();
});

test('onEnrolled는 과정을 다시 불러온다', () => {
  mockUseCourse.mockReturnValue({ ...course([openSession(5)]), reload });
  renderPage({ renderSessionAction: actionSlot });

  fireEvent.click(screen.getByRole('button', { name: '완료 10' }));

  expect(reload).toHaveBeenCalledTimes(1);
});

test('과정이 종료되면 ctx.courseClosed가 true다', () => {
  const closed = course([openSession(5)]);
  mockUseCourse.mockReturnValue({ ...closed, data: { ...closed.data, status: 'CLOSED' }, reload });
  renderPage({ renderSessionAction: actionSlot });

  expect(screen.getByText('액션-10-busy:false-closed:true')).toBeInTheDocument();
});

test('과정 정보와 회차(일정, 장소, 정원, 남은 자리)를 보여 준다', () => {
  mockUseCourse.mockReturnValue(course([openSession(5)]));

  renderPage();

  expect(screen.getByRole('heading', { name: 'Spring Boot 입문' })).toBeInTheDocument();
  expect(screen.getByText('스프링 부트 기초')).toBeInTheDocument();
  const row = screen.getAllByRole('row')[1];
  expect(within(row).getByRole('cell', { name: '2026-12-01' })).toBeInTheDocument();
  expect(within(row).getByRole('cell', { name: '본관 301호' })).toBeInTheDocument();
  expect(within(row).getByRole('cell', { name: '20' })).toBeInTheDocument();
  expect(within(row).getByRole('cell', { name: '5' })).toBeInTheDocument();
});

test('회차가 없으면 안내 문구를 보여 준다', () => {
  mockUseCourse.mockReturnValue(course([]));

  renderPage();

  expect(screen.getByText('등록된 회차가 없습니다.')).toBeInTheDocument();
  expect(screen.queryByRole('table')).not.toBeInTheDocument();
});

test('없는 과정(404)이면 안내와 목록 링크를 보여 준다', () => {
  mockUseCourse.mockReturnValue({ data: undefined, loading: false, error: undefined, notFound: true });

  renderPage();

  expect(screen.getByRole('alert')).toHaveTextContent('과정을 찾을 수 없습니다.');
  expect(screen.getByRole('link', { name: '← 목록으로' })).toHaveAttribute('href', '/');
});

test('불러오기에 실패하면 에러 메시지를 보여 준다', () => {
  mockUseCourse.mockReturnValue({ data: undefined, loading: false, error: new Error('fail'), notFound: false });

  renderPage();

  expect(screen.getByRole('alert')).toHaveTextContent('과정 정보를 불러오지 못했습니다.');
});
