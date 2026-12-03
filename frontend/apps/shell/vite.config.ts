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

export default defineConfig(({ mode }) => {
  // build:deploy(--mode deploy)면 remote를 같은 서버의 /mfe/... 에서, 아니면 개발용 localhost에서 받는다
  const entry = (port: number, name: string) =>
    mode === 'deploy' ? `/mfe/${name}/remoteEntry.js` : `http://localhost:${port}/remoteEntry.js`;
  return {
    plugins: [
      react(),
      federation({
        name: 'shell',
        remotes: {
          courseMfe: {
            type: 'module',
            name: 'courseMfe',
            entry: entry(3001, 'course'),
          },
          enrollmentMfe: {
            type: 'module',
            name: 'enrollmentMfe',
            entry: entry(3002, 'enrollment'),
          },
        },
        shared,
        dts: false,
      }),
    ],
    build: { target: 'esnext' },
    server: { port: 3000, strictPort: true, proxy },
    preview: { port: 3000, strictPort: true, proxy },
  };
});
