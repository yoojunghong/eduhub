import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { federation } from '@module-federation/vite';

// enrollment-mfe는 remote(3002): 신청 버튼·내 신청 내역·회차 명단을 shell(host)에 노출한다.
// shared는 shell과 같아야 singleton이 하나로 합쳐진다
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
  // build:deploy(--mode deploy)면 /mfe/enrollment/ 아래에서 서비스된다
  base: mode === 'deploy' ? '/mfe/enrollment/' : '/',
  plugins: [
    react(),
    federation({
      name: 'enrollmentMfe',
      filename: 'remoteEntry.js',
      exposes: {
        './EnrollButton': './src/components/EnrollButton.tsx',
        './MyEnrollmentsPage': './src/pages/MyEnrollmentsPage.tsx',
        './RosterPage': './src/pages/RosterPage.tsx',
      },
      shared,
      dts: false,
    }),
  ],
  build: { target: 'esnext' },
  server: { port: 3002, strictPort: true, proxy },
  preview: { port: 3002, strictPort: true, proxy },
}));
