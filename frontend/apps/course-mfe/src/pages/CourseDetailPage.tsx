import { Link as RouterLink } from 'react-router-dom';
import {
  Alert,
  Button,
  Chip,
  CircularProgress,
  Stack,
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableRow,
  Typography,
} from '@mui/material';
import { useState, type ReactNode } from 'react';
import type { SessionResponse } from '@eduhub/api-client';
import { useCourse } from '../hooks/useCourse';

/** 신청 결과 안내. 슬롯(enrollment-mfe)이 ctx.onResult로 넘기면 상세 화면이 Alert로 보여 준다. */
export interface EnrollNotice {
  severity: 'success' | 'info' | 'error';
  message: string;
}

/** 회차 행의 신청 슬롯이 받는 컨텍스트. 신청 중 잠금과 결과 안내는 상세 화면이 가진다. */
export interface SessionActionContext {
  courseClosed: boolean;
  busy: boolean;
  onBusyChange: (busy: boolean) => void;
  onResult: (notice: EnrollNotice | undefined) => void;
  onEnrolled: () => void;
}

function BackToList() {
  return (
    <Button component={RouterLink} to="/" sx={{ alignSelf: 'flex-start' }}>
      ← 목록으로
    </Button>
  );
}

/** 과정을 찾을 수 없을 때의 안내. 잘못된 주소(/courses/abc)에서도 쓴다. */
export function CourseNotFound() {
  return (
    <Stack spacing={2}>
      <Alert severity="warning">과정을 찾을 수 없습니다. 종료되었거나 없는 과정입니다.</Alert>
      <BackToList />
    </Stack>
  );
}

/** 과정 상세와 회차 목록(FR-02). 상태 칩·신청 버튼은 슬롯으로 받는다. */
export function CourseDetailPage({
  id,
  renderSessionStatus,
  renderSessionAction,
}: {
  id: number;
  renderSessionStatus?: (session: SessionResponse) => ReactNode;
  renderSessionAction?: (session: SessionResponse, ctx: SessionActionContext) => ReactNode;
}) {
  const { data, loading, error, notFound, reload } = useCourse(id);
  const [enrolling, setEnrolling] = useState(false);
  const [result, setResult] = useState<EnrollNotice>();

  if (loading && !data) return <CircularProgress />;
  if (notFound) return <CourseNotFound />;
  if (error || !data)
    return (
      <Stack spacing={2}>
        <Alert severity="error">과정 정보를 불러오지 못했습니다.</Alert>
        <BackToList />
      </Stack>
    );

  const sessions = data.sessions ?? [];

  return (
    <Stack spacing={2}>
      <BackToList />
      <Stack direction="row" spacing={1} alignItems="center">
        <Typography variant="h6" component="h2">
          {data.title}
        </Typography>
        <Chip size="small" label={data.category} />
        {data.status === 'CLOSED' && <Chip size="small" color="default" label="종료" />}
      </Stack>
      {data.description && <Typography color="text.secondary">{data.description}</Typography>}

      <Typography variant="subtitle1" component="h3">
        회차
      </Typography>
      {result && (
        <Alert severity={result.severity} onClose={() => setResult(undefined)}>
          {result.message}
        </Alert>
      )}
      {sessions.length === 0 ? (
        <Typography color="text.secondary">등록된 회차가 없습니다.</Typography>
      ) : (
        <Table>
          <TableHead>
            <TableRow>
              <TableCell>일정</TableCell>
              <TableCell>장소</TableCell>
              <TableCell align="right">정원</TableCell>
              <TableCell align="right">남은 자리</TableCell>
              <TableCell>상태</TableCell>
              <TableCell align="right">신청</TableCell>
            </TableRow>
          </TableHead>
          <TableBody>
            {sessions.map((s) => {
              return (
                <TableRow key={s.id}>
                  <TableCell>{s.startDate}</TableCell>
                  <TableCell>{s.place}</TableCell>
                  <TableCell align="right">{s.capacity}</TableCell>
                  <TableCell align="right">{s.remainingSeats}</TableCell>
                  <TableCell>{renderSessionStatus?.(s)}</TableCell>
                  <TableCell align="right">
                    {renderSessionAction?.(s, {
                      courseClosed: data.status === 'CLOSED',
                      busy: enrolling,
                      onBusyChange: setEnrolling,
                      onResult: setResult,
                      onEnrolled: reload,
                    })}
                  </TableCell>
                </TableRow>
              );
            })}
          </TableBody>
        </Table>
      )}
    </Stack>
  );
}
