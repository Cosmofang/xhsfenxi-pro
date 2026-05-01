#!/bin/bash
# publish_to_clawhub.sh — 一键发布 xhsfenxi-pro 到 clawHub
#
# 用法：
#   bash scripts/publish_to_clawhub.sh <version> [changelog]
#
# 例：
#   bash scripts/publish_to_clawhub.sh 2.1.3 "v2.1.3 修复 X 问题"
#
# 前置：
#   - 已在 clawhub.ai 接受过 MIT-0 协议（首次发布需 web UI 勾选一次）
#   - 已 clawhub login 拿到 token（存在 ~/Library/Application Support/clawhub/config.json）
#
# 关键发现（v2.1.2 突破）：
#   API 接受 license 的字段是 acceptLicenseTerms（不在公开文档里）
#   通过 web bundle 反编译得到。CLI 没暴露这个 flag，但 API 直接传就行。

set -e

VERSION="${1:?用法: $0 <version> [changelog]}"
CHANGELOG="${2:-Auto-published via API}"

# 自动定位 skill 目录（脚本在 scripts/ 下）
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"

# 读 token
CONFIG="$HOME/Library/Application Support/clawhub/config.json"
if [ ! -f "$CONFIG" ]; then
  echo "❌ Token 文件不存在：$CONFIG"
  echo "请先运行：clawhub login"
  exit 1
fi
TOKEN=$(python3 -c "import json; print(json.load(open('$CONFIG'))['token'])")

# 读 skill 元数据
SLUG=$(python3 -c "import json; print(json.load(open('$SKILL_DIR/_meta.json'))['slug'])")
DISPLAY_NAME=$(python3 -c "
import json
d = json.load(open('$SKILL_DIR/package.json'))
print(d.get('displayName', d['name'].replace('-', ' ').title()))
")

cd "$SKILL_DIR"

# 收集文件（排除 __pycache__ / *.pyc / .clawhub / xhsfenxi 旧目录）
FILE_ARGS=()
while IFS= read -r f; do
  FILE_ARGS+=("-F" "files=@$f")
done < <(find . -type f \( -name '*.py' -o -name '*.md' -o -name '*.json' -o -name '*.js' \) \
  ! -path './__pycache__/*' ! -path '*/__pycache__/*' \
  ! -name '*.pyc' ! -path './xhsfenxi/*' ! -path './.clawhub/*')

NUM_FILES=$((${#FILE_ARGS[@]} / 2))
echo "📦 准备发布: $SLUG@$VERSION ($NUM_FILES 个文件)"

# 构造 payload（关键字段：acceptLicenseTerms=true）
PAYLOAD=$(python3 -c "
import json
print(json.dumps({
    'slug': '$SLUG',
    'displayName': '$DISPLAY_NAME',
    'version': '$VERSION',
    'changelog': '''$CHANGELOG'''.strip(),
    'tags': ['latest', 'v$(echo $VERSION | cut -d. -f1).$(echo $VERSION | cut -d. -f2)'],
    'acceptLicenseTerms': True,
}, ensure_ascii=False))
")

echo "🚀 调用 publish API..."
RESPONSE_FILE=$(mktemp)
HTTP_CODE=$(/usr/bin/curl -sS -o "$RESPONSE_FILE" -w "%{http_code}" \
  "https://clawhub.ai/api/v1/skills" \
  -H "Authorization: Bearer $TOKEN" \
  -F "payload=$PAYLOAD" \
  "${FILE_ARGS[@]}")

echo ""
echo "HTTP $HTTP_CODE"
cat "$RESPONSE_FILE"
echo ""

if [ "$HTTP_CODE" = "200" ]; then
  VERSION_ID=$(python3 -c "import json; print(json.load(open('$RESPONSE_FILE'))['versionId'])")
  echo ""
  echo "✅ 发布成功！"
  echo "   slug: $SLUG"
  echo "   version: $VERSION"
  echo "   versionId: $VERSION_ID"
  echo "   主页: https://clawhub.ai/$SLUG"
  echo "   安装: clawhub install $SLUG"
  rm -f "$RESPONSE_FILE"
  exit 0
else
  echo ""
  echo "❌ 发布失败"
  echo ""
  echo "常见原因："
  echo "  - HTTP 400 'Version already exists' → 版本号已存在，升一个号"
  echo "  - HTTP 400 'MIT-0 license terms must be accepted' → 首次发布需先在 clawhub.ai web 上勾选过一次"
  echo "  - HTTP 401 → token 过期，重新 clawhub login"
  rm -f "$RESPONSE_FILE"
  exit 1
fi
