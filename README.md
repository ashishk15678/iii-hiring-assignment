# Distributed iii Quickstart — DevOps Assignment

Deploys the Alchemyst **iii quickstart** (Qwen3-0.6B inference) across four
`t2.micro` EC2 instances on AWS. Workers communicate via WebSocket RPC over a
private VPC subnet. A nginx reverse proxy on the sole public VM is the only
internet-facing endpoint.

**Cost target:** ~$0 for short-lived demos on a fresh AWS account (750 free
`t2.micro` hours/month). Tear down when done.

---

## Architecture

![Architecture](architecture.png)

### RPC Flow

```
curl POST /v1/chat/completions
   │
   ▼  port 80
nginx (VM1)
   │
   ▼  127.0.0.1:3111
iii-http worker (built-in)
   │
   ▼  ws://VM1:49134  (engine dispatch)
caller-worker — TypeScript (VM2)
   │  http::chat_completions handler
   │
   ▼  ws://VM1:49134  (cross-VM RPC — never leaves the VPC)
inference-worker — Python (VM3)
   │  inference::chat handler
   │  loads Qwen3-0.6B, runs generation
   │
   ▼  response bubbles back through the engine
{"result": {"response": "...", "success": "..."}}
```

---

## File Structure

```
.
├── terraform/
│   ├── main.tf                  # Provider + AMI data sources
│   ├── variables.tf             # All configurable inputs
│   ├── vpc.tf                   # VPC, subnets, IGW, route tables
│   ├── security_groups.tf       # Firewall rules for each VM role
│   ├── ec2.tf                   # 4 EC2 instances (fck-nat, engine, 2 workers)
│   ├── outputs.tf               # Public IP + ready-made curl commands
│   ├── terraform.tfvars.example # Fill this in before deploying
│   └── user_data/
│       ├── vm1_engine.sh.tpl    # Engine + nginx bootstrap
│       ├── vm2_caller.sh.tpl    # TypeScript caller-worker bootstrap
│       └── vm3_inference.sh.tpl # Python inference-worker bootstrap (+ swap)
├── workers/
│   ├── caller-worker/
│   │   ├── src/worker.ts        # HTTP + RPC handler
│   │   └── package.json
│   └── inference-worker/
│       ├── inference_worker.py  # Qwen3-0.6B handler
│       └── requirements.txt
├── config.yaml                  # iii engine config
└── README.md
```

---

## API Reference

### Health check

```bash
curl http://<PUBLIC_IP>/health
```

```json
{"status": "ok"}
```

### Math — add two numbers (basic quickstart)

```bash
curl -X POST http://<PUBLIC_IP>/math/add-two-numbers \
  -H "Content-Type: application/json" \
  -d '{"a": 10, "b": 20}'
```

```json
{"c": 30}
```

### Inference — chat completions (OpenAI-compatible)

```bash
curl -X POST http://<PUBLIC_IP>/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [
      {"role": "user", "content": "Explain quantum entanglement in one sentence."}
    ]
  }'
```

```json
{
  "result": {
    "response": "Quantum entanglement is a phenomenon where two particles...",
    "success": "Workers are interoperating seamlessly across the private subnet."
  }
}
```

**Request schema**

| Field                | Type   | Required | Description                                 |
|----------------------|--------|----------|---------------------------------------------|
| `messages`           | Array  | Yes      | Chat history in OpenAI format               |
| `messages[].role`    | String | Yes      | `"user"`, `"assistant"`, or `"system"`      |
| `messages[].content` | String | Yes      | Message text                                |

> **Note:** First inference request after boot triggers model loading (~60–120 s
> on t2.micro). Subsequent requests are faster (~20–40 s) as the model stays
> resident in memory + swap.

---

## Deploy from Scratch

### Prerequisites

- AWS account (fresh account has 750 free `t2.micro` hours/month for 12 months)
- [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.5
- AWS CLI configured: `aws configure`
- An EC2 key pair created in your target region:
  ```
  AWS Console → EC2 → Key Pairs → Create key pair
  ```

### Steps

```bash
# 1. Clone this repo
git clone <your-repo-url>
cd devops-assignment

# 2. Configure Terraform variables
cd terraform
cp terraform.tfvars.example terraform.tfvars

# Edit terraform.tfvars:
#   key_name   = "your-keypair-name"
#   admin_cidr = "$(curl -s https://checkip.amazonaws.com)/32"
nano terraform.tfvars

# 3. Initialise Terraform
terraform init

# 4. Preview what will be created (read this carefully!)
terraform plan

# 5. Deploy (~3–4 minutes for infrastructure)
terraform apply

# 6. Wait for bootstrap to complete (~5–10 minutes for packages + model download)
#    Watch progress on VM1:
ssh -i ~/.ssh/<key>.pem ec2-user@$(terraform output -raw api_gateway_public_ip) \
  "sudo tail -f /var/log/user-data.log"

# 7. Test
curl $(terraform output -raw api_gateway_public_ip)/health
curl -X POST http://$(terraform output -raw api_gateway_public_ip)/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"messages":[{"role":"user","content":"Hello!"}]}'

# 8. IMPORTANT: Tear down when done to stay within free tier
terraform destroy
```

### What Terraform creates

| Resource            | Count | Cost                                    |
|---------------------|-------|-----------------------------------------|
| VPC + subnets + IGW | 1 each| Free                                    |
| Route tables        | 2     | Free                                    |
| Security groups     | 3     | Free                                    |
| EC2 t2.micro        | 4     | 750 hrs/month free (first 12 months)    |
| EBS gp3 (8+8+8+16 GB)| 4   | 30 GB free; ~$0.16/mo for 10 GB excess  |
| **NAT Gateway**     | **0** | **Replaced by fck-nat EC2 = $0**        |
| Elastic IPs         | 0     | Free (auto-assigned IPs used instead)   |

> **Free tier note:** The free tier gives **750 total `t2.micro` hours per
> month**. With 4 instances running simultaneously you burn through that in
> 750 ÷ 4 = **187 hours (~7.8 days)**. Keep the stack running only during
> testing and run `terraform destroy` when done.

### SSH access

```bash
# Direct SSH to VM1 (engine, public)
ssh -i ~/.ssh/<key>.pem ec2-user@<PUBLIC_IP>

# SSH to a worker VM via VM1 as jump host
ssh -J ec2-user@<PUBLIC_IP> ec2-user@<WORKER_PRIVATE_IP>

# Check worker service logs
journalctl -u caller-worker -f
journalctl -u inference-worker -f
```

### Debugging checklist

```bash
# On VM1: is the engine up?
systemctl status iii-engine
curl localhost:3111/health

# On VM1: is nginx running?
systemctl status nginx
curl localhost/health

# On VM2: is the caller-worker connected?
journalctl -u caller-worker -n 50

# On VM3: has the model finished loading? (takes ~2 min)
journalctl -u inference-worker -n 50

# Check private → internet connectivity (via fck-nat)
# From VM2 or VM3:
curl -s https://checkip.amazonaws.com
```

---

## Production Hardening

Before exposing this to real traffic, I would address:

**Security**

- **HTTPS:** Add an ACM certificate via an Application Load Balancer, or run
  Certbot on nginx for Let's Encrypt. Currently all traffic is plain HTTP.
- **Authentication:** Put an API key or JWT requirement on the `/v1/` endpoints.
  The iii HTTP worker supports middleware; a simple `Authorization` header check
  is enough for an internal tool.
- **Secrets management:** Move any API keys or model tokens from environment
  variables into AWS SSM Parameter Store or Secrets Manager.
- **SSH hardening:** Disable password auth (already off on AL2023), restrict
  `admin_cidr` to a known IP range, consider AWS Session Manager instead of a
  public SSH port.
- **IMDSv2 enforcement:** Set `http_tokens = "required"` on all instances to
  block metadata SSRF attacks.

**Reliability**

- **Auto Scaling Groups (min=1):** Wrap each instance in an ASG so AWS
  automatically replaces a crashed instance. The engine's state SQLite file
  should be moved to an EBS volume that survives instance replacement.
- **Engine IP stability:** Use a fixed private IP (`private_ip` in `aws_instance`)
  so workers don't need reconfiguration if the engine is replaced.
- **Health checks:** ALB target-group health checks on `/health` to route
  traffic away from degraded instances.

**Observability**

- Ship systemd journal logs to CloudWatch Logs via the CloudWatch agent.
- The iii engine already exposes Prometheus metrics on port 9464 — wire
  these to a Grafana dashboard.
- Add distributed tracing (OpenTelemetry) across the worker call chain.

---

## What I'd Do Differently for a 100x Larger Model

A 100× model (e.g. 60B parameters, ~120 GB in FP16) needs a fundamentally
different architecture:

**Compute**

- Replace `t2.micro` inference VMs with GPU instances: `p4d.24xlarge` (8× A100
  80 GB) or `g5.12xlarge` (4× A10G) for a budget option.
- Use tensor parallelism (via vLLM or TGI) to split the model across multiple
  GPUs or nodes.
- Apply 4-bit GPTQ/AWQ quantisation to halve VRAM requirements (~30 GB for a
  60B model) so it fits on a single A100.

**Latency decoupling**

- A synchronous HTTP → RPC chain becomes painful at 10–30 s inference latency.
  Replace it with an async queue (SQS or Redis Streams): clients POST a job ID,
  poll `/v1/results/{job_id}`, and workers consume from the queue. This lets
  the API tier respond immediately and scale independently of inference.

**Storage**

- Do not bake model weights into a Docker image (that's a 120 GB image).
  Store weights on Amazon EFS or S3 and have workers download them at startup.
- Use S3 + a KV-cache store (Redis or DynamoDB) to persist KV caches for
  repeated system prompts.

**Autoscaling**

- Run workers on EKS with KEDA scaling on queue depth — add GPU nodes when
  the queue is long, scale down to zero overnight.
- Use EC2 Spot Instances for burst capacity at 60–90 % discount; Spot
  interruptions are tolerable because each job is in the queue and retried.

---

*Built for the Alchemyst AI DevOps Internship Assignment — May 2026.*
https://github.com/Alchemyst-ai/hiring/tree/main/may-2026/devops/quickstart
