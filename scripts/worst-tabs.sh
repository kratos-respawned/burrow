#!/bin/sh
# Opens the worst realistic set of tabs in a running Burrow build: enough tabs to overflow, then same-named worktrees, long ticket slugs and other scripts last, so they stay on screen.
# Usage: scripts/worst-tabs.sh [path to Burrow.app] [tab count]
set -e
app=${1:-build/Burrow.app}
count=${2:-30}
root=$(mktemp -d)/tabs
i=0
while [ $i -lt $((count - 12)) ]; do
  mkdir -p "$root/more-$i" && open -a "$app" "$root/more-$i"
  i=$((i + 1))
done
open -a "$app" /
for name in \
  recurring-goals/backend-core sandwich-leave/backend-core payroll-fix/backend-core \
  "PB-4821-sandwich-leave-chain-rules-for-half-day-and-holiday-overlap" \
  x "Tài liệu thiết kế" "日本語のプロジェクト資料" "مشروع الرواتب" "📦 releases" \
  "Straße" "Q3 report (final) (2)"; do
  mkdir -p "$root/$name" && open -a "$app" "$root/$name"
done
echo "$root"
