#!/bin/bash
# 在服务器上以 root 运行：把 /tmp/ineermostwords-api-pkg 里的代码安装到 /opt/ineermostwords-api
# 幂等：重复执行只更新代码并重启服务，不覆盖已有数据库。
set -euo pipefail

PKG_DIR="${1:-/tmp/ineermostwords-api-pkg}"
APP_DIR=/opt/ineermostwords-api
DATA_DIR="$APP_DIR/data"
ENV_FILE="$APP_DIR/ineermostwords.env"
SERVICE_NAME=ineermostwords-api

if ! id ineermostwords >/dev/null 2>&1; then
  useradd --system --no-create-home --shell /sbin/nologin ineermostwords
fi

mkdir -p "$APP_DIR" "$DATA_DIR"
install -m 755 "$PKG_DIR/app.py" "$APP_DIR/app.py"
install -m 755 "$PKG_DIR/admin.py" "$APP_DIR/admin.py"
install -m 644 "$PKG_DIR/deploy/ineermostwords-api.service" "/etc/systemd/system/$SERVICE_NAME.service"

if [ ! -f "$ENV_FILE" ]; then
  cat > "$ENV_FILE" <<EOF
INNERMOSTWORDS_DB=$DATA_DIR/ineermostwords.db
INNERMOSTWORDS_HOST=127.0.0.1
INNERMOSTWORDS_PORT=8787
INNERMOSTWORDS_JWT_EXPIRATION=2592000
EOF
  chmod 600 "$ENV_FILE"
  echo "[install] created $ENV_FILE"
fi
# 清掉历史版本留下的管理令牌（用户系统已对齐 youdazi，使用 JWT）
sed -i '/^INNERMOSTWORDS_ADMIN_TOKEN=/d' "$ENV_FILE"
if ! grep -q '^INNERMOSTWORDS_JWT_SECRET=' "$ENV_FILE"; then
  echo "INNERMOSTWORDS_JWT_SECRET=$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')" >> "$ENV_FILE"
  echo "[install] generated INNERMOSTWORDS_JWT_SECRET"
fi
if grep -q '^INNERMOSTWORDS_JWT_EXPIRATION=86400$' "$ENV_FILE"; then
  sed -i 's/^INNERMOSTWORDS_JWT_EXPIRATION=86400$/INNERMOSTWORDS_JWT_EXPIRATION=2592000/' "$ENV_FILE"
  echo "[install] updated INNERMOSTWORDS_JWT_EXPIRATION to 2592000"
fi
if ! grep -q '^INNERMOSTWORDS_JWT_EXPIRATION=' "$ENV_FILE"; then
  echo "INNERMOSTWORDS_JWT_EXPIRATION=2592000" >> "$ENV_FILE"
fi
# SMTP 配置（INNERMOSTWORDS_SMTP_HOST/PORT/USERNAME/PASSWORD/FROM）按需手工写入 $ENV_FILE；
# 缺少时验证码接口会返回「邮件发送失败，请稍后重试」

chown -R ineermostwords:ineermostwords "$APP_DIR"
chmod 750 "$DATA_DIR"
chmod 600 "$ENV_FILE"

systemctl daemon-reload
systemctl enable "$SERVICE_NAME" >/dev/null
systemctl restart "$SERVICE_NAME"
sleep 1
systemctl --no-pager --full status "$SERVICE_NAME" | head -15

# 初始化默认问卷（幂等）
runuser -u ineermostwords -- env INNERMOSTWORDS_DB="$DATA_DIR/ineermostwords.db" PYTHONDONTWRITEBYTECODE=1 \
  python3 "$APP_DIR/admin.py" seed-survey
