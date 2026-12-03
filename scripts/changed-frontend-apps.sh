#!/usr/bin/env bash
# scripts/changed-frontend-apps.sh - 배포할 프론트 앱을 JSON 배열로 고른다 (GitHub Actions 출력: apps=[...])
# 순서: remote 먼저, shell 마지막 (새 shell이 새 remote를 찾도록)
# 입력(환경 변수): EVENT(push|workflow_dispatch), INPUT_APP(all|앱 이름), BEFORE(push 직전 커밋), GITHUB_SHA
set -euo pipefail
ALL='["course-mfe","enrollment-mfe","shell"]'

if [[ "${EVENT:-push}" == "workflow_dispatch" ]]; then          # 수동 실행: 고른 앱 (all이면 셋 다)
  case "${INPUT_APP:-all}" in
    all) echo "apps=$ALL" ;;
    shell|course-mfe|enrollment-mfe) echo "apps=[\"$INPUT_APP\"]" ;;
    *) echo "unknown app: $INPUT_APP" >&2; exit 1 ;;
  esac
  exit 0
fi

# 비교 기준(push 직전 커밋)이 없으면(새 브랜치, 강제 푸시 등) 셋 다
if [[ -z "${BEFORE:-}" || "$BEFORE" =~ ^0+$ ]] || ! git cat-file -e "$BEFORE^{commit}" 2>/dev/null; then
  echo "apps=$ALL"; exit 0
fi
changed=$(git diff --name-only "$BEFORE" "${GITHUB_SHA:-HEAD}" -- frontend)

# 공통 파일(api-client 등 packages/, 루트 package.json·lock, frontend/tsconfig*.json)이 바뀌면 셋 다
if grep -qE '^frontend/(packages/|package(-lock)?\.json$|tsconfig[^/]*\.json$)' <<<"$changed"; then echo "apps=$ALL"; exit 0; fi

apps=()
for app in course-mfe enrollment-mfe shell; do
  if grep -q "^frontend/apps/$app/" <<<"$changed"; then apps+=("\"$app\""); fi
done
echo "apps=[$(IFS=,; echo "${apps[*]:-}")]"
