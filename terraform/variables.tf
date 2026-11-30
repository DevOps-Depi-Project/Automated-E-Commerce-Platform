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

variable "root_volume_gb" {
  description = "Root disk size in GiB (OS + Docker images + database)."
  type        = number
  default     = 20
}

variable "vpc_cidr" {
  description = "Address range of the project VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Address range of the public subnet that holds the server."
  type        = string
  default     = "10.20.1.0/24"
}

variable "public_subnet_b_cidr" {
  description = "Second public subnet (another availability zone), created for the load balancer."
  type        = string
  default     = "10.20.2.0/24"
}

variable "private_subnet_cidrs" {
  description = "Two private subnets (two availability zones), created for the RDS database."
  type        = list(string)
  default     = ["10.20.11.0/24", "10.20.12.0/24"]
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
