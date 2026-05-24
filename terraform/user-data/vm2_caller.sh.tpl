#!/bin/bash
# vm2_caller.sh.tpl — bootstraps the TypeScript caller-worker on VM2 (private subnet)
# Terraform interpolates: engine_private_ip, quickstart_repo, quickstart_path
set -euxo pipefail
exec > >(tee /var/log/user-data.log | logger -t user-data) 2>&1

ENGINE_IP="${engine_private_ip}"
ENGINE_WS="ws://$ENGINE_IP:49134"

# ── 1. System packages ────────────────────────────────────────────────────────
dnf update -y
dnf install -y git

# ── 2. Node.js 20 ────────────────────────────────────────────────────────────
dnf install -y nodejs npm

# ── 3. Install iii CLI ────────────────────────────────────────────────────────
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
ln -sf /root/.iii/bin/iii /usr/local/bin/iii
export PATH="/root/.iii/bin:$PATH"

# ── 4. Clone quickstart ───────────────────────────────────────────────────────
git clone --depth 1 ${quickstart_repo} /opt/hiring
cp -r /opt/hiring/${quickstart_path} /opt/quickstart
chown -R ec2-user:ec2-user /opt/quickstart

# ── 5. Install caller-worker npm dependencies ─────────────────────────────────
cd /opt/quickstart/workers/caller-worker
npm install

# ── 6. Systemd unit ──────────────────────────────────────────────────────────
# III_ENGINE_URL tells the iii SDK which engine to connect to.
# We point it at the private IP of VM1 — traffic stays inside the VPC.
cat > /etc/systemd/system/caller-worker.service << SVCEOF
[Unit]
Description=iii caller-worker (TypeScript)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/opt/quickstart
ExecStart=/usr/local/bin/iii worker start ./workers/caller-worker
Restart=always
RestartSec=10
Environment=III_ENGINE_URL=$ENGINE_WS
Environment=PATH=/usr/local/bin:/usr/bin:/bin

[Install]
WantedBy=multi-user.target
SVCEOF

systemctl daemon-reload
systemctl enable --now caller-worker

echo "VM2 bootstrap complete — caller-worker connecting to $ENGINE_WS"
