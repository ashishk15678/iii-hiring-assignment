# ─────────────────────────────────────────────────────────────────────────────
# fck-nat security group
# Must accept ALL traffic from the private subnet (it's a router).
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_security_group" "fck_nat" {
  name        = "${var.project}-fcknat-sg"
  description = "fck-nat instance: pass-through NAT for private subnet"
  vpc_id      = aws_vpc.main.id

  # Accept anything from the private subnet so workers can reach the internet.
  ingress {
    description = "All traffic from private subnet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.private_subnet_cidr]
  }

  # Unrestricted egress so NAT-translated packets can reach the internet.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-fcknat-sg" }
}

# ─────────────────────────────────────────────────────────────────────────────
# VM1 — Engine / API Gateway (public subnet)
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_security_group" "engine" {
  name        = "${var.project}-engine-sg"
  description = "iii engine + nginx reverse proxy"
  vpc_id      = aws_vpc.main.id

  # HTTP from anywhere — this is the only public-facing port.
  ingress {
    description = "HTTP API"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH only from your admin IP.
  ingress {
    description = "SSH from admin"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  # iii WebSocket engine — reachable only from inside the VPC.
  # Workers in the private subnet connect here.
  ingress {
    description = "iii WebSocket engine (VPC only)"
    from_port   = 49134
    to_port     = 49134
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # iii HTTP API — internal only (nginx proxies port 80 → here).
  ingress {
    description = "iii HTTP REST (VPC only)"
    from_port   = 3111
    to_port     = 3111
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-engine-sg" }
}

# ─────────────────────────────────────────────────────────────────────────────
# VM2 + VM3 — Workers (private subnet)
# NEVER reachable from the public internet.
# ─────────────────────────────────────────────────────────────────────────────
resource "aws_security_group" "workers" {
  name        = "${var.project}-workers-sg"
  description = "Private worker VMs — no public ingress"
  vpc_id      = aws_vpc.main.id

  # SSH only via the engine VM acting as bastion.
  ingress {
    description = "SSH from engine (bastion)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.public_subnet_cidr]
  }

  # Workers expose no inbound ports; they initiate outbound WS connections
  # to the engine. All inter-worker communication flows through the engine.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-workers-sg" }
}
