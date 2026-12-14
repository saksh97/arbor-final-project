output "jump_public_ip" {
  description = "Public IP of the jump server."
  value       = aws_instance.jump.public_ip
}

output "backend_private_ip" {
  description = "Private IP of the Kubernetes backend VM."
  value       = aws_instance.backend.private_ip
}

output "ssh_jump" {
  description = "SSH into the jump server."
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${aws_instance.jump.public_ip}"
}

output "ssh_backend" {
  description = "SSH into the backend VM through the jump server."
  value       = "ssh -i ${local_sensitive_file.private_key.filename} -J ubuntu@${aws_instance.jump.public_ip} ubuntu@${aws_instance.backend.private_ip}"
}

output "urls" {
  description = "Service URLs (forwarded by the jump server; reachable only from admin_cidr)."
  value = {
    argocd     = "http://${aws_instance.jump.public_ip}:${local.node_ports.argocd}"
    prometheus = "http://${aws_instance.jump.public_ip}:${local.node_ports.prometheus}"
    grafana    = "http://${aws_instance.jump.public_ip}:${local.node_ports.grafana}"
    app        = "http://${aws_instance.jump.public_ip}:${local.node_ports.app}"
  }
}
