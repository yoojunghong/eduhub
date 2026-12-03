// remote(Module Federation)가 노출하는 모듈의 타입. remote 코드를 import하지 않고 모양만 맞춘다.
declare module 'courseMfe/CourseListPage' {
  export function CourseListPage(): JSX.Element;
}

declare module 'courseMfe/CourseDetailPage' {
  import type { ReactNode } from 'react';
  import type { SessionResponse } from '@eduhub/api-client';

  export interface EnrollNotice {
    severity: 'success' | 'info' | 'error';
    message: string;
  }
  export interface SessionActionContext {
    courseClosed: boolean;
    busy: boolean;
    onBusyChange: (busy: boolean) => void;
    onResult: (notice: EnrollNotice | undefined) => void;
    onEnrolled: () => void;
  }
  export function CourseDetailPage(props: {
    id: number;
    renderSessionStatus?: (session: SessionResponse) => ReactNode;
    renderSessionAction?: (session: SessionResponse, ctx: SessionActionContext) => ReactNode;
  }): JSX.Element;
  export function CourseNotFound(): JSX.Element;
}

declare module 'courseMfe/CourseAdminPage' {
  export function CourseAdminPage(): JSX.Element;
}

declare module 'courseMfe/CourseAdminDetailPage' {
  export function CourseAdminDetailPage(props: { id: number }): JSX.Element;
}

declare module 'enrollmentMfe/EnrollButton' {
  import type { SessionResponse } from '@eduhub/api-client';

  export function EnrollButton(props: {
    session: SessionResponse;
    loggedIn: boolean;
    courseClosed: boolean;
    busy: boolean;
    onBusyChange: (busy: boolean) => void;
    onResult: (notice: { severity: 'success' | 'info' | 'error'; message: string } | undefined) => void;
    onEnrolled: () => void;
  }): JSX.Element;
  export function SessionStatusChip(props: { session: SessionResponse }): JSX.Element;
}

declare module 'enrollmentMfe/MyEnrollmentsPage' {
  export function MyEnrollmentsPage(): JSX.Element;
}

declare module 'enrollmentMfe/RosterPage' {
  export function RosterPage(props: { sessionId: number }): JSX.Element;
}
