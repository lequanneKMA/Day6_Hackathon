#!/bin/bash
set -e

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BACKEND_URL="http://localhost:8000/docs"
BACKEND_PORT=8000
TUNNEL_LOG="$ROOT_DIR/tunnel.log"

echo "🔎 0. Kiểm tra Python backend ở port ${BACKEND_PORT}..."
if ! curl -fsS --max-time 5 "$BACKEND_URL" > /dev/null; then
  echo "❌ Backend chưa chạy. Mở terminal khác và chạy:"
  echo "   cd $ROOT_DIR/smart-bill-splitting"
  echo "   python3 api.py"
  exit 1
fi

echo "🧹 Dọn tunnel localhost.run cũ nếu còn chạy..."
pkill -f 'ssh .*nokey@localhost.run' 2>/dev/null || true
: > "$TUNNEL_LOG"

echo "🔄 1. Đang mở tunnel cho Backend bằng localhost.run..."
ssh -T -o StrictHostKeyChecking=no -R 80:localhost:${BACKEND_PORT} nokey@localhost.run > "$TUNNEL_LOG" 2>&1 &
SSH_PID=$!

cleanup() {
  kill $SSH_PID 2>/dev/null || true
}
trap cleanup EXIT

echo "⏳ Đang chờ lấy URL (mất khoảng 8 giây)..."
sleep 8
URL=$(grep -o 'https://[a-zA-Z0-9.-]*\.lhr\.life' "$TUNNEL_LOG" | tail -n 1)

if [ -z "$URL" ]; then
  echo "❌ Lỗi: Không lấy được URL. Log:"
  cat "$TUNNEL_LOG"
  exit 1
fi

echo "✅ Đã tạo URL Backend thành công: $URL"
echo "🔎 Test tunnel..."
if ! curl -fsS --max-time 15 "$URL/docs" > /dev/null; then
  echo "❌ Tunnel tạo URL nhưng không forward được vào backend. Log:"
  cat "$TUNNEL_LOG"
  exit 1
fi

echo "🔄 2. Cập nhật URL vào Frontend..."
sed -i "s|^VITE_API_URL=.*|VITE_API_URL=$URL|g" "$ROOT_DIR/codebase/frontend/.env"

echo "🚀 3. Build và Deploy Frontend mới lên mây..."
cd "$ROOT_DIR/codebase/frontend"
npm run build
npx wrangler pages deploy dist --project-name smart-bill-splitter-web

echo ""
echo "🎉 XONG! BẠN VÀO LINK CLOUDFLARE Ở TRÊN ĐỂ DÙNG NHÉ!"
echo "⚠️ CHÚ Ý: ĐỪNG TẮT TERMINAL NÀY! CỨ TREO MÁY Ở ĐÂY ĐỂ GIÁM KHẢO CHẤM!"
trap - EXIT
wait $SSH_PID
