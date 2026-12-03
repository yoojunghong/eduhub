import { useState, type FormEvent } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { Alert, Button, Stack, TextField, Typography } from '@mui/material';
import { useAuth } from './AuthContext';
import { isDevMode } from './devMode';
import { apiErrorStatus } from '@eduhub/api-client';

const BAD_CREDENTIALS = '사번 또는 비밀번호가 올바르지 않습니다.';
const SERVER_UNAVAILABLE = '서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.';

interface LoginState {
  from?: { pathname: string; search?: string; hash?: string };
  expired?: boolean;
}

export function LoginPage() {
  const { login, expired } = useAuth();
  const navigate = useNavigate();
  const state = (useLocation().state ?? {}) as LoginState;
  const [employeeNo, setEmployeeNo] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    if (submitting) return;
    setSubmitting(true);
    setError(null);
    try {
      await login(employeeNo.trim(), password);
      const from = state.from;
      navigate(from ? `${from.pathname}${from.search ?? ''}${from.hash ?? ''}` : '/', { replace: true });
    } catch (e) {
      // 401만 자격 증명 오류다. 서버가 꺼져 있거나 5xx면 비밀번호 탓으로 보이지 않게 한다.
      setError(apiErrorStatus(e) === 401 ? BAD_CREDENTIALS : SERVER_UNAVAILABLE);
      setSubmitting(false);
    }
  };

  return (
    <Stack component="form" spacing={2} onSubmit={submit} sx={{ maxWidth: 360, mx: 'auto' }}>
      <Typography variant="h5" component="h1">
        로그인
      </Typography>
      {(expired || state.expired) && <Alert severity="info">다시 로그인해 주세요.</Alert>}
      {error && <Alert severity="error">{error}</Alert>}
      <TextField label="사번" value={employeeNo} onChange={(e) => setEmployeeNo(e.target.value)} autoFocus required />
      <TextField label="비밀번호" type="password" value={password} onChange={(e) => setPassword(e.target.value)} required />
      <Button type="submit" variant="contained" disabled={submitting}>
        로그인
      </Button>
      {isDevMode() && (
        <Typography variant="caption" color="text.secondary">
          개발용 계정: E1001·E1002·A0001 / dev-password
        </Typography>
      )}
    </Stack>
  );
}
