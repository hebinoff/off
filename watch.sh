#!/data/data/com.termux/files/usr/bin/bash
# 监听 docs/ 与 properdocs.yml，变化后自动构建、提交并部署
cd "$HOME/hebinoff" || exit 1

STAMP=".last_publish"
touch "$STAMP"
log() { echo "[$(date '+%m-%d %H:%M:%S')] $*"; }

publish() {
  if [ -z "$(git status --porcelain)" ]; then
    log "无改动，跳过"
    return 0
  fi
  . .venv/bin/activate
  log "构建中…"
  if ! properdocs build > build.log 2>&1; then
    log "构建失败，本次不发布"
    tail -6 build.log
    deactivate 2>/dev/null
    return 1
  fi
  git add -A
  git commit -q -m "自动发布 $(date '+%Y-%m-%d %H:%M')" || true
  if ! git push -q origin main; then
    log "推送 main 失败（网络或密钥问题），稍后重试"
    deactivate 2>/dev/null
    return 1
  fi
  if ! properdocs gh-deploy --force > deploy.log 2>&1; then
    log "gh-deploy 失败，详见 deploy.log"
    deactivate 2>/dev/null
    return 1
  fi
  log "已发布 $(git rev-parse --short HEAD)"
  deactivate 2>/dev/null
}

log "监听启动，目录：$(pwd)"
while true; do
  sleep 8
  if [ -n "$(find docs properdocs.yml -newer "$STAMP" -print -quit 2>/dev/null)" ]; then
    sleep 5
    publish
    touch "$STAMP"
  fi
done
