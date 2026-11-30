variable "project" {
  description = "Name prefix and Project tag for every resource."
  type        = string
  default     = "depi-ecommerce"
}

variable "aws_region" {
  description = "AWS region. AWS Free plan accounts may only use the region chosen at sign-up (set it in terraform.tfvars)."
  type        = string
  default     = "eu-central-1"
}

variable "instance_type" {
  description = "EC2 size. t3.small (2 GiB) runs the 9 containers comfortably."
  type        = string
  default     = "t3.small"
}

variable "enable_load_balancer" {
  description = "Put an Application Load Balancer (ELB) in front of the server (load_balancer.tf)."
  type        = bool
  default     = false
}

variable "enable_database" {
  description = "Create a managed PostgreSQL database (RDS) and let the Compose deployment use it (database.tf)."
  type        = bool
  default     = false
}

variable "db_instance_class" {
  description = "RDS size. db.t4g.micro (2 vCPU, 1 GiB) is free-tier eligible."
  type        = string
  default     = "db.t4g.micro"
}

variable "admin_password" {
  description = "Password of the store's admin account on a new server. Empty = a random one generated on the server."
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.admin_password == "" || can(regex("^[A-Za-z0-9_.@!-]{8,72}$", var.admin_password))
    error_message = "admin_password must be empty or 8-72 characters: letters, digits and _ . @ ! -"
  }
}

variable "jenkins_inventory_path" {
  description = "Optional second copy of the Ansible inventory for a local Jenkins, e.g. /var/lib/depi-ecommerce/hosts.ini. Empty = none."
  type        = string
  default     = ""
}

variable "ssh_public_key_path" {
  description = "Public key installed on the server for SSH/Ansible. Create it with ssh-keygen (see README)."
  type        = string
  default     = "~/.ssh/depi-ecommerce.pub"
}

variable "admin_cidr" {
  description = "Who may SSH to the server, e.g. \"203.0.113.7/32\". Empty = your current public IP only."
  type        = string
  default     = ""

  validation {
    condition     = var.admin_cidr == "" || can(cidrhost(var.admin_cidr, 0))
    error_message = "admin_cidr must be empty or a CIDR block such as 203.0.113.7/32."
  }
}

variable "deploy_mode" {
  description = "How the server runs the application: \"compose\" (Docker Compose, ansible/site.yml) or \"k3s\" (Kubernetes, ansible/k3s.yml)."
  type        = string
  default     = "compose"

  validation {
    condition     = contains(["compose", "k3s"], var.deploy_mode)
    error_message = "deploy_mode must be \"compose\" or \"k3s\"."
  }
}
