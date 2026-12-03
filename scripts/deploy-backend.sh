#!/usr/bin/env bash
# scripts/deploy-backend.sh - deploy-backend.ps1과 같은 순서(Linux·macOS·Git Bash용, 배포 순서 시험용).
# 작업 스케줄러 대신 pid 파일로 백엔드를 멈추고 켠다.
# 사용: scripts/deploy-backend.sh --jar <eduhub-<버전>.jar> | --rollback | --version <버전>
#       환경 변수 BACKEND_ROOT(기본: 프로젝트 루트의 run/backend), HEALTH_URL, KEEP, SPRING_PROFILE
# 설정 파일 config/application.properties: DB_URL, DB_USERNAME, DB_PASSWORD, EDUHUB_JWT_SECRET 넷이 모두 있을 때만 새로 쓴다
# (EDUHUB_WEB_ROOT는 선택). 넷 모두 없으면 기존 파일 그대로, 일부만 있으면 오류. 설정 내용은 출력하지 않는다.
set -euo pipefail
ROOT="${BACKEND_ROOT:-$(cd "$(dirname "$0")/.." && pwd)/run/backend}"
HEALTH_URL="${HEALTH_URL:-http://localhost:8080/api/health}"
KEEP="${KEEP:-5}"
STOP_WAIT="${STOP_WAIT:-60}"; START_WAIT="${START_WAIT:-180}"   # 중지·기동 대기 한도(초). 전환 1회 최악 약 4분

mode=deploy; jar=""; version=""
case "${1:-}" in
  --jar) jar="${2:?--jar 다음에 파일을 지정하세요}" ;;
  --rollback) mode=rollback ;;
  --version) mode=version; version="${2:?--version 다음에 버전을 지정하세요}" ;;
  *) echo "사용: $0 --jar <파일> | --rollback | --version <버전>" >&2; exit 2 ;;
esac

CFG="$ROOT/config/application.properties"
CFG_KEYS="DB_URL DB_USERNAME DB_PASSWORD EDUHUB_JWT_SECRET"
SECRET_VARS="$CFG_KEYS EDUHUB_WEB_ROOT"

# 설정 파일을 새로 쓸지 먼저 판단한다 (일부만 있으면 아무것도 바꾸기 전에 중단)
given=0; missing=""
for k in $CFG_KEYS; do if [ -n "${!k:-}" ]; then given=$((given + 1)); else missing="$missing $k"; fi; done
if [ "$given" -gt 0 ] && [ "$given" -lt 4 ]; then
  echo "설정 값이 일부만 넘어왔습니다. 없는 항목:$missing (넷 모두 주거나, 넷 모두 비워 기존 설정 파일을 쓰세요)" >&2; exit 1
fi
write_cfg=0; [ "$given" -eq 4 ] && write_cfg=1
cfg_changed=0

mkdir -p "$ROOT/releases" "$ROOT/logs" "$ROOT/config"

mark() { [ -f "$ROOT/$1" ] && tr -d '[:space:]' < "$ROOT/$1" || true; }
set_mark() { if [ -n "$2" ]; then printf '%s\n' "$2" > "$ROOT/$1"; else rm -f "$ROOT/$1"; fi; }
COURSES_URL="${HEALTH_URL%/api/health}/api/v1/courses"
up() { curl -fsS -m 10 "$HEALTH_URL" >/dev/null 2>&1; }                # 프로세스가 떠 있는지 (헬스)
ready() { curl -fsS -m 5 "$HEALTH_URL" >/dev/null 2>&1 && curl -fsS -m 5 "$COURSES_URL" >/dev/null 2>&1; }   # 성공 기준: 헬스 200 다음 과정 목록 200 (기동 대기 중 요청은 5초 제한)
cfg_had_old=0
err=""
log() { printf '%s %s\n' "$(date '+%F %T')" "$1" >> "$ROOT/deploy-history.log"; echo "$1"; }
check_version() { [[ $1 =~ ^[0-9A-Za-z._-]+$ ]] || { echo "버전에 쓸 수 없는 문자가 있습니다: $1" >&2; exit 1; }; }

write_config() {   # 넷이 모두 넘어왔을 때만. 실패하면 되돌리도록 이전 파일을 남긴다
  [ "$write_cfg" -eq 1 ] || return 0
  if [ -f "$CFG" ]; then cp "$CFG" "$CFG.prev"; cfg_had_old=1; fi
  cfg_changed=1   # 쓰는 도중 실패해도 복원 대상이 되도록 먼저 표시
  local k v
  {
    for k in $CFG_KEYS; do v="${!k}"; printf '%s=%s\n' "$k" "${v//\\/\\\\}"; done   # properties 형식: 백슬래시는 두 개로
    if [ -n "${EDUHUB_WEB_ROOT:-}" ]; then printf 'EDUHUB_WEB_ROOT=%s\n' "${EDUHUB_WEB_ROOT//\\//}"; fi
  } > "$CFG"
}

restore_config() {   # 이번 실행에서 바꾼 설정을 원래대로 (원래 없던 파일이면 지운다)
  [ "$cfg_changed" -eq 1 ] || return 0
  if [ -f "$CFG.prev" ]; then cp "$CFG.prev" "$CFG"; rm -f "$CFG.prev"
  elif [ "$cfg_had_old" -eq 0 ]; then rm -f "$CFG"; fi
  cfg_changed=0
}

stop_backend() {
  if [ -f "$ROOT/backend.pid" ]; then kill "$(cat "$ROOT/backend.pid")" 2>/dev/null || true; rm -f "$ROOT/backend.pid"; fi
  local t0=$SECONDS   # 경과 시간 기준 (최대 STOP_WAIT초)
  while [ $((SECONDS - t0)) -lt "$STOP_WAIT" ]; do up || return 0; sleep 1; done
  up || return 0
  err="백엔드가 멈추지 않습니다 (다른 프로세스가 8080을 쓰는지 확인)"; return 1
}
start_backend() {   # 작업 폴더를 ROOT로: Spring Boot가 ROOT/config/application.properties를 읽는다
  (cd "$ROOT" || exit 1
   # 배포에 쓴 비밀 값 환경 변수는 넘기지 않는다: 설정 파일만 쓰게 (Windows 작업 스케줄러와 같은 조건)
   # shellcheck disable=SC2086
   nohup env $(printf -- '-u %s ' $SECRET_VARS) \
     java -jar current.jar --spring.profiles.active="${SPRING_PROFILE:-staging}" --logging.file.name="$ROOT/logs/eduhub.log" >/dev/null 2>&1 &
   echo $! > "$ROOT/backend.pid")   # java 프로세스의 pid
}
switch_to() {   # 성공하면 0
  local src="$ROOT/releases/eduhub-$1.jar"
  [ -f "$src" ] || { err="보관된 버전이 없습니다: $src"; return 1; }
  stop_backend || return 1
  cp "$src" "$ROOT/current.jar" || { err="current.jar 교체 실패"; return 1; }
  start_backend || { err="백엔드 시작 실패"; return 1; }
  local t0=$SECONDS
  while [ $((SECONDS - t0)) -lt "$START_WAIT" ]; do
    ready && return 0
    kill -0 "$(cat "$ROOT/backend.pid")" 2>/dev/null || return 1   # 프로세스가 이미 죽었으면 바로 실패
    sleep 1
  done
  return 1
}

old="$(mark current.txt)"
case $mode in
  rollback) target="$(mark previous.txt)"
            [ -n "$target" ] || { echo "되돌릴 이전 버전이 없습니다 (롤백은 한 단계만. 더 이전은 --version <버전>)" >&2; exit 1; } ;;
  version)  check_version "$version"; target="$version" ;;
  deploy)   [ -f "$jar" ] || { echo "배포할 jar가 없습니다: $jar" >&2; exit 1; }
            name="$(basename "$jar")"
            [[ $name =~ ^eduhub-(.+)\.jar$ ]] || { echo "jar 이름은 eduhub-<버전>.jar 이어야 합니다: $name" >&2; exit 1; }
            target="${BASH_REMATCH[1]}"; check_version "$target"
            cp "$jar" "$ROOT/releases/$name" ;;
esac
[ -f "$ROOT/releases/eduhub-$target.jar" ] || { echo "보관된 버전이 없습니다: $ROOT/releases/eduhub-$target.jar" >&2; exit 1; }

if write_config && switch_to "$target"; then ok=1; else ok=0; fi
if [ "$ok" -eq 1 ]; then
  rm -f "$CFG.prev"   # 성공하면 이전 설정 사본은 지운다
  set_mark current.txt "$target"
  if [ $mode = rollback ]; then set_mark previous.txt ""; set_mark broken.txt "$old"
  else set_mark broken.txt ""; if [ -n "$old" ] && [ "$old" != "$target" ]; then set_mark previous.txt "$old"; fi; fi
  log "배포 완료: $target (이전: ${old:-없음})$([ $mode = rollback ] && echo ' [롤백]' || true)"
else
  set_mark broken.txt "$target"
  if [ -n "$err" ]; then why="오류: $err"; else why="$HEALTH_URL, $COURSES_URL 가 200으로 응답하지 않음"; fi
  restore_config   # 바꾼 설정은 항상 원래대로
  if [ -n "$old" ]; then   # 이전 버전이 있으면 (같은 버전이어도) 항상 되돌려 본다
    log "실패: $target ($why). $old 로 되돌립니다. 로그: $ROOT/logs/eduhub.log"
    err=""
    if switch_to "$old"; then :; else log "되돌린 $old 도 응답하지 않습니다${err:+ ($err)}. 런북의 수동 절차로 확인하세요"; fi
  else
    log "실패: $target ($why). 되돌릴 이전 버전이 없습니다(첫 배포). 멈춘 채 끝나지 않도록 현재 jar로 다시 시작해 봅니다. 로그: $ROOT/logs/eduhub.log"
    if [ -f "$ROOT/current.jar" ]; then start_backend || log "다시 시작 실패. 런북의 수동 절차로 확인하세요"; fi
  fi
  exit 1
fi

# 오래된 버전 정리: 최근 KEEP개와 현재·직전 버전은 남긴다
cur="$(mark current.txt)"; prev="$(mark previous.txt)"
ls -t "$ROOT"/releases/eduhub-*.jar | tail -n +$((KEEP + 1)) | while read -r f; do
  case "$(basename "$f")" in "eduhub-$cur.jar"|"eduhub-$prev.jar") ;; *) rm -f "$f" ;; esac
done
