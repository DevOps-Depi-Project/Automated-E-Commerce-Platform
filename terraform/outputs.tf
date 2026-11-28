output "public_ip" {
  description = "Fixed public IP of the server."
  value       = aws_eip.app.public_ip
}

output "app_url" {
  description = "Storefront URL once Ansible has deployed the application."
  value       = "http://${aws_eip.app.public_ip}"
}

output "ssh_command" {
  description = "SSH into the server from the infra toolbox."
  value       = "ssh -i ~/.ssh/depi-ecommerce ubuntu@${aws_eip.app.public_ip}"
}

output "ssh_allowed_from" {
  description = "CIDR allowed to SSH (your IP when admin_cidr is empty)."
  value       = local.admin_cidr
}

output "instance_id" {
  value = aws_instance.app.id
}

output "ami" {
  description = "Ubuntu image used for the server."
  value       = data.aws_ami.ubuntu.name
}

output "load_balancer_url" {
  description = "Storefront through the load balancer (enable_load_balancer = true)."
  value       = var.enable_load_balancer ? "http://${aws_lb.app[0].dns_name}" : null
}

output "database_endpoint" {
  description = "RDS address used by the services (enable_database = true)."
  value       = var.enable_database ? aws_db_instance.main[0].address : null
}

output "deploy_mode" {
  description = "compose or k3s; decides which Ansible playbook (and Jenkins deploy) applies."
  value       = var.deploy_mode
}
