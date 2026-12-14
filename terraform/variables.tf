variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "ap-south-1"
}

variable "project_name" {
  description = "Prefix used for naming and tagging every resource."
  type        = string
  default     = "gitops-demo"
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR block of the public subnet (jump server + NAT gateway)."
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "CIDR block of the private subnet (Kubernetes backend VM)."
  type        = string
  default     = "10.0.2.0/24"
}

variable "admin_cidr" {
  description = "Your public IP in CIDR form (e.g. 203.0.113.7/32). Only this range can reach the jump server."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.admin_cidr))
    error_message = "admin_cidr must be a valid CIDR block, e.g. 203.0.113.7/32."
  }
}

variable "jump_instance_type" {
  description = "Instance type of the jump server."
  type        = string
  default     = "t3.micro"
}

variable "backend_instance_type" {
  description = "Instance type of the Kubernetes backend VM. Needs at least 2 vCPU / 4 GB; t3.large is recommended with Prometheus."
  type        = string
  default     = "t3.large"
}

variable "backend_volume_size" {
  description = "Root volume size (GB) of the backend VM."
  type        = number
  default     = 30
}

variable "kubernetes_minor_version" {
  description = "Kubernetes minor version installed with kubeadm (must exist on pkgs.k8s.io)."
  type        = string
  default     = "1.33"
}

variable "git_repo_url" {
  description = "HTTPS URL of THIS repository (public). If set, the backend VM clones it and bootstraps ArgoCD automatically."
  type        = string
  default     = ""
}

variable "git_revision" {
  description = "Git branch ArgoCD tracks."
  type        = string
  default     = "main"
}
