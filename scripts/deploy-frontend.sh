#!/usr/bin/env bash
# scripts/deploy-frontend.sh - deploy-frontend.ps1과 같은 동작 (macOS·Linux)
# 사용: bash scripts/deploy-frontend.sh <shell|course-mfe|enrollment-mfe> [빌드 폴더] [--rollback]
#       WEB_ROOT 환경 변수로 화면 폴더 지정 (기본: 프로젝트 루트의 run/web)
set -euo pipefail
APP="${1:?앱 이름 (shell|course-mfe|enrollment-mfe)}"; SRC=""; ROLLBACK=false
for arg in "${@:2}"; do
  if [[ "$arg" == "--rollback" ]]; then ROLLBACK=true; else SRC="$arg"; fi
done
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${WEB_ROOT:-$HERE/../run/web}"
case "$APP" in
  shell) TARGET=shell; ENTRY=index.html ;;
  course-mfe) TARGET=mfe/course; ENTRY=remoteEntry.js ;;
  enrollment-mfe) TARGET=mfe/enrollment; ENTRY=remoteEntry.js ;;
  *) echo "알 수 없는 앱: $APP" >&2; exit 1 ;;
esac
DEST="$ROOT/$TARGET"; PREV="$DEST.prev"; NEW="$DEST.new"; BROKEN="$DEST.broken"

if $ROLLBACK; then
  [[ -d "$PREV" ]] || { echo "되돌릴 이전 버전이 없습니다: $PREV" >&2; exit 1; }
  rm -rf "$BROKEN"
  MOVED=false
  if [[ -d "$DEST" ]]; then mv "$DEST" "$BROKEN"; MOVED=true; fi
  if ! mv "$PREV" "$DEST"; then
    if $MOVED && [[ -d "$BROKEN" ]]; then mv "$BROKEN" "$DEST"; fi   # 실패하면 현재 버전을 제자리로
    exit 1
  fi
  echo "롤백 완료: $APP <- 이전 버전 ($DEST). 문제가 된 버전은 $BROKEN"
  exit 0
fi

SRC="${SRC:-$HERE/../frontend/apps/$APP/dist}"
[[ -f "$SRC/$ENTRY" ]] || { echo "빌드 결과가 없습니다: $SRC/$ENTRY (npm run build:deploy 먼저)" >&2; exit 1; }

# 1) 새 버전을 옆 폴더(.new)에 모두 복사
rm -rf "$NEW"; mkdir -p "$(dirname "$DEST")"; cp -r "$SRC" "$NEW"
# 2) 이름만 바꿔 교체: 현재 -> .prev, .new -> 현재
#    직전 보관본은 .prev.old로 옮겨 두었다가 교체가 끝난 뒤 지운다 (중간에 실패해도 롤백 보관본이 남게)
PREV_OLD="$PREV.old"
rm -rf "$PREV_OLD"
if [[ -d "$PREV" ]]; then mv "$PREV" "$PREV_OLD"; fi
if [[ -d "$DEST" ]] && ! mv "$DEST" "$PREV"; then
  if [[ -d "$PREV_OLD" ]]; then mv "$PREV_OLD" "$PREV"; fi   # 현재 버전은 그대로, 보관본 원복
  exit 1
fi
if ! mv "$NEW" "$DEST"; then
  # 실패하면 이전 버전을 제자리로, 그게 끝난 뒤에만 보관본(.prev.old)도 원복
  if [[ -d "$PREV" ]] && ! mv "$PREV" "$DEST"; then
    echo "복구 실패: $PREV 를 $DEST 로 직접 옮기세요. 이전 보관본은 $PREV_OLD 에 있습니다 (다음 배포 전에 옮길 것)" >&2
    exit 1
  fi
  if [[ -d "$PREV_OLD" ]]; then mv "$PREV_OLD" "$PREV"; fi
  exit 1
fi
rm -rf "$PREV_OLD"
echo "배포 완료: $APP -> $DEST"
