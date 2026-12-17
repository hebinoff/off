#!/bin/bash
# 修正版：显式 export 令牌，并用自检确认 askpass 能取到凭据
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
export GITHUB_TOKEN

echo "=== 1. 校验令牌 ==="
USER_JSON=$(curl -s -H "Authorization: Bearer $GITHUB_TOKEN" https://api.github.com/user)
LOGIN=$(printf '%s' "$USER_JSON" | .venv/bin/python -c "import json,sys;print(json.load(sys.stdin).get('login',''))")
echo "login = ${LOGIN:-<失败>}"
[ -z "$LOGIN" ] && { echo "令牌无效，停止"; exit 1; }
export GIT_LOGIN="$LOGIN"

echo "=== 2. askpass 自检 ==="
ASKPASS=$(mktemp)
cat > "$ASKPASS" <<'EOS'
#!/bin/sh
case "$1" in
  *Username*) printf '%s' "$GIT_LOGIN" ;;
  *Password*) printf '%s' "$GITHUB_TOKEN" ;;
esac
EOS
chmod 700 "$ASKPASS"
export GIT_ASKPASS="$ASKPASS" GIT_TERMINAL_PROMPT=0
trap 'rm -f "$ASKPASS"' EXIT
echo "  username = [$("$ASKPASS" 'Username for https://github.com: ')]"
echo "  password 长度 = $("$ASKPASS" 'Password for https://github.com: ' | wc -c) 字节"

echo "=== 3. 推送 main ==="
git remote remove origin 2>/dev/null
git remote add origin "https://github.com/$REPO.git"
git push -u origin main
rc=$?
echo "main 推送退出码: $rc"
if [ $rc -ne 0 ]; then
  echo "--- 若上面提示 workflow scope，请在令牌补勾 workflow ---"
fi

echo "=== 4. 部署 gh-pages ==="
.venv/bin/properdocs gh-deploy --force 2>&1 | tail -6
echo "gh-deploy 退出码: $?"

echo "=== 5. 远端分支 ==="
GIT_TERMINAL_PROMPT=0 git ls-remote --heads origin 2>&1 | head -5

echo "=== 6. Pages 绑定域名 ==="
API="https://api.github.com/repos/$REPO/pages"
c=$(curl -s -o /dev/null -w "%{http_code}" -X PUT -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" "$API" -d '{"cname":"hebinon.cv","source":{"branch":"gh-pages","path":"/"}}')
echo "PUT cname -> HTTP $c"

echo "=== 7. Pages 状态 ==="
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" "$API" \
  | .venv/bin/python -c "
import json,sys
d=json.load(sys.stdin)
print('  status :', d.get('status'))
print('  cname  :', d.get('cname'))
print('  url    :', d.get('html_url'))
print('  https  :', d.get('https_enforced'))
"
echo "=== 完成 ==="
