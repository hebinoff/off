#!/bin/bash
# hebinoff/off 发布脚本 —— 令牌运行时输入，不落盘
set -u
REPO="hebinoff/off"
cd "$HOME/hebinoff" || exit 1

if [ -z "${GITHUB_TOKEN:-}" ]; then
  printf "粘贴 GitHub PAT（输入不回显）: "
  read -rs GITHUB_TOKEN
  echo
fi
if [ -z "${GITHUB_TOKEN:-}" ]; then echo "未提供令牌，退出"; exit 1; fi

# 用 GIT_ASKPASS 传凭据，令牌不出现在命令行和 remote URL 里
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
trap 'rm -f "$ASKPASS"' EXIT

echo "=== 1. 配置远程 ==="
git remote remove origin 2>/dev/null
git remote add origin "https://github.com/$REPO.git"
git branch -M main
echo "origin -> https://github.com/$REPO.git"

echo "=== 2. 构建并部署 gh-pages ==="
.venv/bin/properdocs gh-deploy --force 2>&1 | tail -4

echo "=== 3. 推送 main ==="
git push -u origin main 2>&1 | tail -3

echo "=== 4. 启用 Pages ==="
API="https://api.github.com/repos/$REPO/pages"
code=$(curl -s -o /tmp/_pg1.json -w "%{http_code}" -X POST \
  -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$API" -d '{"source":{"branch":"gh-pages","path":"/"}}')
echo "POST 创建 Pages: HTTP $code"
[ "$code" = "409" ] && echo "（已存在，继续）"

echo "=== 5. 绑定 hebinon.cv ==="
code=$(curl -s -o /tmp/_pg2.json -w "%{http_code}" -X PUT \
  -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$API" -d '{"cname":"hebinon.cv","source":{"branch":"gh-pages","path":"/"}}')
echo "PUT 设置域名: HTTP $code"
grep -o '"cname": *"[^"]*"' /tmp/_pg2.json 2>/dev/null

echo "=== 6. 当前 Pages 状态 ==="
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" "$API" \
  | "$PREFIX/bin/python" -c "
import json,sys
try:
    d=json.load(sys.stdin)
    print('  status   :', d.get('status'))
    print('  cname    :', d.get('cname'))
    print('  html_url :', d.get('html_url'))
    print('  https    :', d.get('https_enforced'))
    print('  source   :', d.get('source'))
except Exception as e:
    print('  解析失败:', e)
"
rm -f /tmp/_pg1.json /tmp/_pg2.json
echo
echo "完成。DNS 配好后（Cloudflare 灰云），回到对话告诉我，我来验证证书与强制 HTTPS。"
