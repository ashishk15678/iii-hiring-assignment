# ─────────────────────────────────────────────────────────────────────────────
# fck-nat instance  (public subnet, auto-assigned public IP, no Elastic IP)
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_instance" "fck_nat" {
  ami                         = data.aws_ami.fck_nat.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.fck_nat.id]
  key_name                    = var.key_name

  # CRITICAL: disable source/destination check so the instance can forward
  # packets that are not addressed to its own IP.
  source_dest_check = false

  # fck-nat AMI self-configures IP forwarding and iptables masquerade on boot.
  # No user_data needed.

  tags = { Name = "${var.project}-fcknat" }
}

# ─────────────────────────────────────────────────────────────────────────────
# VM1 — Engine + nginx  (public subnet, auto-assigned public IP)
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_instance" "engine" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.engine.id]
  key_name                    = var.key_name

  # 8 GB stays within the 30 GB free-tier EBS allowance.
  root_block_device {
    volume_type = "gp3"
    volume_size = 8
  }

  user_data = templatefile("${path.module}/user_data/vm1_engine.sh.tpl", {
    quickstart_repo = var.quickstart_repo
    quickstart_path = var.quickstart_path
  })

  tags = { Name = "${var.project}-engine" }

  depends_on = [aws_internet_gateway.main]
}

# ─────────────────────────────────────────────────────────────────────────────
# VM2 — TypeScript caller-worker  (private subnet, no public IP)
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_instance" "caller_worker" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.workers.id]
  key_name               = var.key_name

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
  }

  user_data = templatefile("${path.module}/user_data/vm2_caller.sh.tpl", {
    engine_private_ip = aws_instance.engine.private_ip
    quickstart_repo   = var.quickstart_repo
    quickstart_path   = var.quickstart_path
  })

  tags = { Name = "${var.project}-caller-worker" }

  # The engine must be running before workers try to connect.
  depends_on = [aws_instance.engine, aws_instance.fck_nat, aws_route_table.private]
}

# ─────────────────────────────────────────────────────────────────────────────
# VM3 — Python inference-worker  (private subnet, no public IP)
# Gets a larger root volume because the Qwen3-0.6B model weights are ~1.2 GB.
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_instance" "inference_worker" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.workers.id]
  key_name               = var.key_name

  # 16 GB: model weights (~1.2 GB) + Python packages (~2 GB) + OS/swap.
  # Still within the 30 GB free-tier EBS budget (8+8+16 = 32 GB — just $0.16
  # extra per month for the 2 GB overage at $0.08/GB-month).
  root_block_device {
    volume_type = "gp3"
    volume_size = 16
  }

  user_data = templatefile("${path.module}/user_data/vm3_inference.sh.tpl", {
    engine_private_ip = aws_instance.engine.private_ip
    quickstart_repo   = var.quickstart_repo
    quickstart_path   = var.quickstart_path
  })

  tags = { Name = "${var.project}-inference-worker" }

  depends_on = [aws_instance.engine, aws_instance.fck_nat, aws_route_table.private]
}
