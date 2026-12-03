import React from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter, Route, Routes, useParams } from 'react-router-dom';
import { MyEnrollmentsPage } from './pages/MyEnrollmentsPage';
import { RosterPage } from './pages/RosterPage';
import { routerFuture } from './routerFuture';

// 단독 실행용(개발 확인). 테마·로그인은 shell이 맡으므로 여기서는 만들지 않는다
function RosterRoute() {
  const { id } = useParams();
  return <RosterPage sessionId={Number(id)} />;
}

createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <BrowserRouter future={routerFuture}>
      <Routes>
        <Route path="/" element={<MyEnrollmentsPage />} />
        <Route path="/admin/sessions/:id/roster" element={<RosterRoute />} />
      </Routes>
    </BrowserRouter>
  </React.StrictMode>,
);
