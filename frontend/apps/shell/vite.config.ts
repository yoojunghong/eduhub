import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { federation } from '@module-federation/vite';

// shell은 host: 화면은 remote(courseMfe 3001, enrollmentMfe 3002)에서 불러온다. 빌드는 remote가 꺼져 있어도 된다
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

export default defineConfig({
  plugins: [
    react(),
    federation({
      name: 'shell',
      remotes: {
        courseMfe: { type: 'module', name: 'courseMfe', entry: 'http://localhost:3001/remoteEntry.js' },
        enrollmentMfe: { type: 'module', name: 'enrollmentMfe', entry: 'http://localhost:3002/remoteEntry.js' },
      },
      shared,
      dts: false,
    }),
  ],
  build: { target: 'esnext' },
  server: { port: 3000, strictPort: true, proxy },
  preview: { port: 3000, strictPort: true, proxy },
});
