#!/bin/bash
# 带诊断的发布脚本
set -u
REPO="hebinoff/off"
LOG="$HOME/hebinoff/deploy.log"
cd "$HOME/hebinoff" || exit 1
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

if [ -z "${GITHUB_TOKEN:-}" ]; then
  printf "粘贴 GitHub PAT（输入不回显）: "
  read -rs GITHUB_TOKEN
  echo
fi
[ -z "${GITHUB_TOKEN:-}" ] && { echo "未提供令牌，退出"; exit 1; }

echo "=== 1. 校验令牌 ==="
code=$(curl -s -o /tmp/_u.json -w "%{http_code}" -H "Authorization: Bearer $GITHUB_TOKEN" https://api.github.com/user)
echo "GET /user -> HTTP $code"
[ "$code" = "200" ] && grep -o '"login": *"[^"]*"' /tmp/_u.json | head -1 || { echo "令牌无效或被拒，停止"; head -c 200 /tmp/_u.json; exit 1; }

echo "=== 2. 校验仓库权限 ==="
code=$(curl -s -o /tmp/_r.json -w "%{http_code}" -H "Authorization: Bearer $GITHUB_TOKEN" https://api.github.com/repos/$REPO)
echo "GET /repos/$REPO -> HTTP $code"
grep -o '"push": *[a-z]*' /tmp/_r.json | head -1
if [ "$code" != "200" ]; then head -c 200 /tmp/_r.json; echo; fi

echo "=== 3. 推送 main ==="
ASKPASS=$(mktemp)
cat > "$ASKPASS" <<'EOS'
#!/bin/sh
case "$1" in
  *Username*) printf '%s' "x-access-token" ;;
  *Password*) printf '%s' "$GITHUB_TOKEN" ;;
esac
EOS
chmod 700 "$ASKPASS"
export GIT_ASKPASS="$ASKPASS" GIT_TERMINAL_PROMPT=0
trap 'rm -f "$ASKPASS" /tmp/_u.json /tmp/_r.json' EXIT

git remote remove origin 2>/dev/null
git remote add origin "https://github.com/$REPO.git"
git push -u origin main
echo "main 推送退出码: $?"

echo "=== 4. 部署 gh-pages ==="
.venv/bin/properdocs gh-deploy --force
echo "gh-deploy 退出码: $?"

echo "=== 5. 远端分支 ==="
git ls-remote --heads origin 2>&1 | head -5

echo "=== 6. 启用 Pages + 绑定域名 ==="
API="https://api.github.com/repos/$REPO/pages"
c1=$(curl -s -o /tmp/_p1.json -w "%{http_code}" -X POST -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" "$API" -d '{"source":{"branch":"gh-pages","path":"/"}}')
echo "POST pages -> HTTP $c1"
[ "$c1" = "409" ] && echo "(Pages 已存在)"
c2=$(curl -s -o /tmp/_p2.json -w "%{http_code}" -X PUT -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" "$API" -d '{"cname":"hebinon.cv","source":{"branch":"gh-pages","path":"/"}}')
echo "PUT cname -> HTTP $c2"
grep -o '"cname": *"[^"]*"' /tmp/_p2.json 2>/dev/null

echo "=== 7. Pages 状态 ==="
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" "$API" | head -c 500
echo
rm -f /tmp/_p1.json /tmp/_p2.json
echo "=== 完成，日志在 ~/hebinoff/deploy.log ==="
