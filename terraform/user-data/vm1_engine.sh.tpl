#!/bin/bash
# vm1_engine.sh.tpl — bootstraps the iii engine + nginx on VM1 (public subnet)
# Terraform interpolates: quickstart_repo, quickstart_path
set -euxo pipefail
exec > >(tee /var/log/user-data.log | logger -t user-data) 2>&1

# ── 1. System packages ────────────────────────────────────────────────────────
dnf update -y
dnf install -y git nginx

# ── 2. Install Node.js 20 (needed by iii CLI which is a Node binary) ──────────
dnf install -y nodejs npm

# ── 3. Install iii engine CLI ─────────────────────────────────────────────────
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
# Make iii available system-wide
ln -sf /root/.iii/bin/iii /usr/local/bin/iii
export PATH="/root/.iii/bin:$PATH"
iii --version

# ── 4. Clone the quickstart project ─────────────────────────────────────────
git clone --depth 1 ${quickstart_repo} /opt/hiring
cp -r /opt/hiring/${quickstart_path} /opt/quickstart
chown -R ec2-user:ec2-user /opt/quickstart

# ── 5. Write the iii engine config ───────────────────────────────────────────
# Listen on all interfaces so workers in the private subnet can reach port 49134
cat > /opt/quickstart/config.yaml << 'IIICFG'
engine:
  host: "0.0.0.0"
  port: 49134
  http_port: 3111
IIICFG

# ── 6. Systemd unit for the iii engine ───────────────────────────────────────
cat > /etc/systemd/system/iii-engine.service << 'SVC'
[Unit]
Description=iii Engine
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/opt/quickstart
ExecStart=/usr/local/bin/iii --config config.yaml
Restart=always
RestartSec=5
Environment=PATH=/usr/local/bin:/usr/bin:/bin

[Install]
WantedBy=multi-user.target
SVC

systemctl daemon-reload
systemctl enable --now iii-engine

# ── 7. nginx reverse-proxy config ────────────────────────────────────────────
# Port 80 → iii HTTP API on port 3111
cat > /etc/nginx/conf.d/iii.conf << 'NGINX'
server {
    listen 80 default_server;
    server_name _;

    # Health endpoint that doesn't touch the engine
    location = /health {
        access_log off;
        return 200 '{"status":"ok"}';
        add_header Content-Type application/json;
    }

    # All other traffic → iii HTTP REST API
    location / {
        proxy_pass         http://127.0.0.1:3111;
        proxy_http_version 1.1;
        proxy_set_header   Host $host;
        proxy_set_header   X-Real-IP $remote_addr;
        proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_read_timeout 120s;
    }

    # WebSocket upgrade path (used by iii console / stream API)
    location /ws {
        proxy_pass         http://127.0.0.1:49134;
        proxy_http_version 1.1;
        proxy_set_header   Upgrade $http_upgrade;
        proxy_set_header   Connection "upgrade";
        proxy_set_header   Host $host;
    }
}
NGINX

# Remove default nginx config that would conflict
rm -f /etc/nginx/conf.d/default.conf

systemctl enable --now nginx

echo "VM1 bootstrap complete"
