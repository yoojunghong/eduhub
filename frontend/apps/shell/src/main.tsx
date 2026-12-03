import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import { CssBaseline, ThemeProvider } from '@mui/material';
import { App } from './App';
import { Layout } from './Layout';
import { routerFuture } from './routerFuture';
import { AuthProvider } from './auth/AuthContext';
import { theme } from './theme';
import { registerUnauthorizedInterceptor } from '@eduhub/api-client';

// 401 처리(토큰 삭제 + 이벤트)는 앱 시작 때 한 번만 등록한다
registerUnauthorizedInterceptor();

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <ThemeProvider theme={theme}>
      <CssBaseline />
      <BrowserRouter future={routerFuture}>
        <AuthProvider>
          <Layout>
            <App />
          </Layout>
        </AuthProvider>
      </BrowserRouter>
    </ThemeProvider>
  </StrictMode>,
);
