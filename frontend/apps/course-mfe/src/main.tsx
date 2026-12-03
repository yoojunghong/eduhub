import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter, Route, Routes, useParams } from 'react-router-dom';
import { registerUnauthorizedInterceptor } from '@eduhub/api-client';
import { routerFuture } from './routerFuture';
import { CourseListPage } from './pages/CourseListPage';
import { CourseDetailPage, CourseNotFound } from './pages/CourseDetailPage';
import { CourseAdminPage } from './pages/admin/CourseAdminPage';

// 단독 실행(개발 확인)용 진입점. 실제 화면 조립·테마·로그인은 shell이 맡는다. 신청 슬롯은 연결하지 않는다
registerUnauthorizedInterceptor();

function DetailRoute() {
  const id = Number(useParams().id);
  return Number.isInteger(id) ? <CourseDetailPage id={id} /> : <CourseNotFound />;
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <BrowserRouter future={routerFuture}>
      <Routes>
        <Route path="/" element={<CourseListPage />} />
        <Route path="/courses/:id" element={<DetailRoute />} />
        <Route path="/admin" element={<CourseAdminPage />} />
      </Routes>
    </BrowserRouter>
  </StrictMode>,
);
