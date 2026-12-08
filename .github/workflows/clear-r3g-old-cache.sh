#!/usr/bin/env bash
set -Eeuo pipefail

# 清理 R3G v25.12.2 旧版按 run_id/run_attempt 创建的 Actions 缓存。
# 默认仅预览；加 --delete 才会真正删除。
# 不匹配 firmware 缓存，也不删除其他工作流缓存。

REPO="IMPLUNA/-R3G-openwrt25.12.2-"
KEY_REGEX='^r3g-v25\.12\.2-Linux-[0-9]+-[0-9]+$'

MODE="${1:---dry-run}"
if [[ "$MODE" != "--dry-run" && "$MODE" != "--delete" ]]; then
  echo "用法：$0 [--dry-run|--delete]"
  exit 2
fi

command -v gh >/dev/null 2>&1 || {
  echo "错误：未找到 GitHub CLI（gh）。"
  exit 1
}

gh auth status >/dev/null 2>&1 || {
  echo "错误：gh 尚未登录。请先执行：gh auth login"
  exit 1
}

echo "仓库：$REPO"
echo "筛选：旧版 run_id/run_attempt 缓存键"
echo

# GitHub REST API 分页读取仓库缓存；仅保留完全匹配的旧缓存键。
CACHE_JSON="$(gh api --paginate "repos/${REPO}/actions/caches?per_page=100" \
  --jq '.actions_caches[] | select(.key | test("^r3g-v25\\.12\\.2-Linux-[0-9]+-[0-9]+$")) | [.id, .key, (.size_in_bytes|tostring)] | @tsv')"

if [[ -z "$CACHE_JSON" ]]; then
  echo "没有找到符合条件的旧缓存，无需清理。"
  exit 0
fi

TOTAL=0
TOTAL_BYTES=0

while IFS=$'\t' read -r CACHE_ID CACHE_KEY CACHE_SIZE; do
  [[ -n "$CACHE_ID" ]] || continue
  TOTAL=$((TOTAL + 1))
  TOTAL_BYTES=$((TOTAL_BYTES + CACHE_SIZE))
  printf 'ID: %-12s  大小: %10s bytes  Key: %s\n' "$CACHE_ID" "$CACHE_SIZE" "$CACHE_KEY"
done <<< "$CACHE_JSON"

echo
printf '共找到 %s 个旧缓存，占用约 %.2f GiB。\n' \
  "$TOTAL" "$(awk -v n="$TOTAL_BYTES" 'BEGIN {print n/1024/1024/1024}')"

if [[ "$MODE" == "--dry-run" ]]; then
  echo
  echo "当前为预览模式，没有删除任何缓存。"
  echo "确认列表无误后，执行：$0 --delete"
  exit 0
fi

echo
read -r -p "确认删除以上全部旧缓存？输入 DELETE 继续：" CONFIRM
if [[ "$CONFIRM" != "DELETE" ]]; then
  echo "已取消，未删除任何缓存。"
  exit 0
fi

DELETED=0
FAILED=0
while IFS=$'\t' read -r CACHE_ID CACHE_KEY CACHE_SIZE; do
  [[ -n "$CACHE_ID" ]] || continue
  if gh api --method DELETE "repos/${REPO}/actions/caches/${CACHE_ID}" >/dev/null; then
    echo "已删除：$CACHE_KEY (ID $CACHE_ID)"
    DELETED=$((DELETED + 1))
  else
    echo "删除失败：$CACHE_KEY (ID $CACHE_ID)" >&2
    FAILED=$((FAILED + 1))
  fi
done <<< "$CACHE_JSON"

echo
echo "清理完成：成功 $DELETED 个，失败 $FAILED 个。"
if (( FAILED > 0 )); then
  exit 1
fi
