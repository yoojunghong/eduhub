import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { federation } from '@module-federation/vite';

// shell(host)과 같은 shared 설정을 써야 react 등이 한 인스턴스로 공유된다
const shared = {
  react: { singleton: true, requiredVersion: '^18.0.0' },
  'react-dom': { singleton: true, requiredVersion: '^18.0.0' },
  'react-router-dom': { singleton: true },
  '@mui/material': { singleton: true },
  '@emotion/react': { singleton: true },
  '@eduhub/api-client': { singleton: true },
  axios: { singleton: true },
};

const proxy = {
  // CORS를 피하려고 /api 요청은 서버가 백엔드(8080)로 넘긴다. 백엔드 코드는 바꾸지 않는다
  '/api': 'http://localhost:8080',
};

export default defineConfig(({ mode }) => ({
  // build:deploy(--mode deploy)면 /mfe/course/ 아래에서 서비스된다
  base: mode === 'deploy' ? '/mfe/course/' : '/',
  plugins: [
    react(),
    federation({
      name: 'courseMfe',
      filename: 'remoteEntry.js',
      exposes: {
        './CourseListPage': './src/pages/CourseListPage.tsx',
        './CourseDetailPage': './src/pages/CourseDetailPage.tsx',
        './CourseAdminPage': './src/pages/admin/CourseAdminPage.tsx',
        './CourseAdminDetailPage': './src/pages/admin/CourseAdminDetailPage.tsx',
      },
      shared,
      dts: false,
    }),
  ],
  build: { target: 'esnext' },
  server: { port: 3001, strictPort: true, proxy },
  preview: { port: 3001, strictPort: true, proxy },
}));
