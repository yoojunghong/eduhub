import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import type { ComponentProps } from 'react';
import type { SessionResponse } from '@eduhub/api-client';
import { routerFuture } from '../routerFuture';
import { EnrollInProgressError, useEnroll } from '../hooks/useEnroll';
import { EnrollButton, SessionStatusChip } from './EnrollButton';

// 신청 호출 방식은 useEnroll.test.ts가 검증한다. 여기서는 버튼·문구·콜백만 본다
jest.mock('../hooks/useEnroll', () => ({
  ...jest.requireActual('../hooks/useEnroll'),
  useEnroll: jest.fn(),
}));
const mockUseEnroll = useEnroll as jest.Mock;
const enroll = jest.fn();
const onBusyChange = jest.fn();
const onResult = jest.fn();
const onEnrolled = jest.fn();

beforeEach(() => {
  enroll.mockReset();
  onBusyChange.mockReset();
  onResult.mockReset();
  onEnrolled.mockReset();
  mockUseEnroll.mockReturnValue({ enroll, enrollingSessionId: undefined });
});

const session = (over: Partial<SessionResponse> = {}): SessionResponse =>
  ({
    id: 10,
    startDate: '2026-12-01',
    place: '본관 301호',
    capacity: 20,
    remainingSeats: 5,
    waitingCount: 0,
    waitlistLimit: 10,
    status: 'OPEN',
    ...over,
  }) as SessionResponse;

function renderButton(over: Partial<ComponentProps<typeof EnrollButton>> = {}) {
  return render(
    <MemoryRouter future={routerFuture}>
      <EnrollButton
        session={session()}
        loggedIn
        courseClosed={false}
        busy={false}
        onBusyChange={onBusyChange}
        onResult={onResult}
        onEnrolled={onEnrolled}
        {...over}
      />
    </MemoryRouter>,
  );
}

test('비로그인이면 신청 버튼 대신 로그인 후 신청 링크를 보여 준다', () => {
  renderButton({ loggedIn: false });

  expect(screen.getByRole('link', { name: '로그인 후 신청' })).toHaveAttribute('href', '/login');
  expect(screen.queryByRole('button')).not.toBeInTheDocument();
});

test('자리가 있으면 신청하고, 확정 안내 뒤 onEnrolled를 부른다', async () => {
  enroll.mockResolvedValue({ id: 1, sessionId: 10, status: 'CONFIRMED' });
  renderButton();

  fireEvent.click(screen.getByRole('button', { name: '신청' }));

  await waitFor(() => expect(onEnrolled).toHaveBeenCalled());
  expect(enroll).toHaveBeenCalledWith(10);
  expect(onResult).toHaveBeenNthCalledWith(1, undefined);
  expect(onResult).toHaveBeenLastCalledWith({ severity: 'success', message: '수강 신청이 확정되었습니다.' });
  expect(onBusyChange.mock.calls).toEqual([[true], [false]]);
});

test('대기 결과에 순번이 있으면 대기 N번으로 안내한다', async () => {
  enroll.mockResolvedValue({ id: 2, sessionId: 10, status: 'WAITING', waitingNumber: 3 });
  renderButton({ session: session({ remainingSeats: 0 }) });

  fireEvent.click(screen.getByRole('button', { name: '대기 신청' }));

  await waitFor(() => expect(onEnrolled).toHaveBeenCalled());
  expect(onResult).toHaveBeenLastCalledWith({ severity: 'info', message: '대기 3번으로 등록되었습니다.' });
});

test('대기 결과에 순번이 없으면 대기자로 등록되었다고 안내한다', async () => {
  enroll.mockResolvedValue({ id: 2, sessionId: 10, status: 'WAITING' });
  renderButton({ session: session({ remainingSeats: 0 }) });

  fireEvent.click(screen.getByRole('button', { name: '대기 신청' }));

  await waitFor(() => expect(onEnrolled).toHaveBeenCalled());
  expect(onResult).toHaveBeenLastCalledWith({ severity: 'info', message: '대기자로 등록되었습니다.' });
});

test('대기 인원이 가득 차면(WAITLIST_FULL) 오류 문구를 알리고 onEnrolled를 부른다', async () => {
  enroll.mockRejectedValue(
    Object.assign(new Error('409'), { response: { status: 409, data: { code: 'WAITLIST_FULL' } } }),
  );
  renderButton({ session: session({ remainingSeats: 0 }) });

  fireEvent.click(screen.getByRole('button', { name: '대기 신청' }));

  await waitFor(() => expect(onEnrolled).toHaveBeenCalled());
  expect(onResult).toHaveBeenLastCalledWith({ severity: 'error', message: '대기 인원이 가득 찼습니다.' });
  expect(onBusyChange).toHaveBeenLastCalledWith(false);
});

test('중복 신청(409)이면 이유를 알리고 onEnrolled를 부른다', async () => {
  enroll.mockRejectedValue(
    Object.assign(new Error('409'), { response: { status: 409, data: { code: 'DUPLICATE_ENROLLMENT' } } }),
  );
  renderButton();

  fireEvent.click(screen.getByRole('button', { name: '신청' }));

  await waitFor(() => expect(onEnrolled).toHaveBeenCalled());
  expect(onResult).toHaveBeenLastCalledWith({
    severity: 'error',
    message: '이미 이 과정에 신청(확정·대기)한 내역이 있습니다.',
  });
});

test('진행 중 두 번째 클릭은 알림·새로 고침 없이 무시하고 busy도 풀지 않는다', async () => {
  enroll.mockRejectedValue(new EnrollInProgressError());
  renderButton();

  fireEvent.click(screen.getByRole('button', { name: '신청' }));

  await waitFor(() => expect(enroll).toHaveBeenCalledWith(10));
  await act(async () => {});
  expect(onResult).toHaveBeenCalledTimes(1); // 시작 시 undefined뿐
  expect(onEnrolled).not.toHaveBeenCalled();
  expect(onBusyChange.mock.calls).toEqual([[true]]);
});

test.each([
  ['busy', { busy: true }, session(), '신청'],
  ['courseClosed', { courseClosed: true }, session(), '신청'],
  ['종료된 회차', {}, session({ status: 'CLOSED' }), '신청'],
  ['대기 상한 도달', {}, session({ remainingSeats: 0, waitingCount: 10 }), '마감'],
  ['정원 1(상한 0)이고 정원이 참', {}, session({ remainingSeats: 0, waitlistLimit: 0 }), '마감'],
])('%s이면 버튼이 비활성이다', (_name, props, s, label) => {
  renderButton({ ...props, session: s });

  expect(screen.getByRole('button', { name: label })).toBeDisabled();
});

test('빈 자리가 있어도 대기자가 있으면 대기 신청 버튼이다', () => {
  renderButton({ session: session({ remainingSeats: 2, waitingCount: 1 }) });

  expect(screen.getByRole('button', { name: '대기 신청' })).toBeEnabled();
});

test.each([
  ['신청 가능', session()],
  ['대기 가능', session({ remainingSeats: 0 })],
  ['마감', session({ remainingSeats: 0, waitingCount: 10 })],
  ['종료', session({ status: 'CLOSED' })],
])('상태 칩: %s', (label, s) => {
  render(<SessionStatusChip session={s} />);

  expect(screen.getByText(label)).toBeInTheDocument();
});
