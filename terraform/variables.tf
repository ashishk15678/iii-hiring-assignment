variable "aws_region" {
  description = "AWS region to deploy into. us-east-1 gives the widest free-tier coverage."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short name used as a prefix on every resource."
  type        = string
  default     = "iii-quickstart"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type    = string
  default = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  type    = string
  default = "10.0.2.0/24"
}

variable "instance_type" {
  description = "All VMs use t2.micro to stay inside the free tier."
  type        = string
  default     = "t2.micro"
}

variable "key_name" {
  description = "Name of an existing EC2 key pair for SSH access."
  type        = string
}

variable "admin_cidr" {
  description = "Your public IP in CIDR form (e.g. 1.2.3.4/32). Only this IP can SSH into VM1."
  type        = string
}

variable "quickstart_repo" {
  description = "Git URL of the Alchemyst quickstart repo to clone on each VM."
  type        = string
  default     = "https://github.com/Alchemyst-ai/hiring.git"
}

variable "quickstart_path" {
  description = "Subdirectory inside the cloned repo that contains config.yaml."
  type        = string
  default     = "may-2026/devops/quickstart"
}
