#!/bin/bash
# vm3_inference.sh.tpl — bootstraps the Python inference-worker on VM3 (private subnet)
# Terraform interpolates: engine_private_ip, quickstart_repo, quickstart_path
set -euxo pipefail
exec > >(tee /var/log/user-data.log | logger -t user-data) 2>&1

ENGINE_IP="${engine_private_ip}"
ENGINE_WS="ws://$ENGINE_IP:49134"

# ── 1. Swap space (CRITICAL for t2.micro + Qwen3-0.6B) ───────────────────────
# t2.micro has 1 GB RAM. Qwen3-0.6B in int4 needs ~500 MB for weights, plus
# ~400 MB for Python + PyTorch runtime. A 4 GB swap file gives headroom.
fallocate -l 4G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
# Reduce swappiness so RAM is preferred over swap when available.
echo 'vm.swappiness=10' >> /etc/sysctl.conf
sysctl -p

# ── 2. System packages ────────────────────────────────────────────────────────
dnf update -y
dnf install -y git python3 python3-pip

# ── 3. Install iii CLI ────────────────────────────────────────────────────────
# The iii CLI is also used on worker VMs to start the Python SDK runtime.
dnf install -y nodejs npm
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
ln -sf /root/.iii/bin/iii /usr/local/bin/iii
export PATH="/root/.iii/bin:$PATH"

# ── 4. Clone quickstart ───────────────────────────────────────────────────────
git clone --depth 1 ${quickstart_repo} /opt/hiring
cp -r /opt/hiring/${quickstart_path} /opt/quickstart
chown -R ec2-user:ec2-user /opt/quickstart

# ── 5. Python dependencies ───────────────────────────────────────────────────
cd /opt/quickstart/workers/inference-worker
pip3 install -r requirements.txt

# ── 6. Systemd unit ──────────────────────────────────────────────────────────
cat > /etc/systemd/system/inference-worker.service << SVCEOF
[Unit]
Description=iii inference-worker (Python / Qwen3-0.6B)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/opt/quickstart
ExecStart=/usr/local/bin/iii worker start ./workers/inference-worker
Restart=always
RestartSec=10
# Point the worker at the engine's private IP — never the public internet.
Environment=III_ENGINE_URL=$ENGINE_WS
Environment=PATH=/usr/local/bin:/usr/bin:/bin
# Limit memory to avoid the OOM killer; inference will be slow but stable.
MemoryMax=900M

[Install]
WantedBy=multi-user.target
SVCEOF

systemctl daemon-reload
systemctl enable --now inference-worker

echo "VM3 bootstrap complete — inference-worker connecting to $ENGINE_WS"
