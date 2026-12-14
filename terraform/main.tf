############################################
# Locals / data
############################################
data "aws_availability_zones" "available" {
  state = "available"
}

# Latest Ubuntu 22.04 LTS (Canonical)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  az = data.aws_availability_zones.available.names[0]

  # Fixed private IPs so Prometheus / nginx can reference them deterministically
  jump_private_ip    = cidrhost(var.public_subnet_cidr, 10)
  backend_private_ip = cidrhost(var.private_subnet_cidr, 10)

  # NodePorts exposed by the cluster and forwarded by the jump server
  node_ports = {
    argocd     = 30080
    prometheus = 30090
    grafana    = 30030
    app        = 30088
  }

  common_tags = {
    Project   = var.project_name
    ManagedBy = "terraform"
  }
}

############################################
# Networking: VPC, IGW, subnets, NAT, routes
############################################
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.project_name}-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "${var.project_name}-igw" }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = true

  tags = { Name = "${var.project_name}-public-subnet" }
}

resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidr
  availability_zone = local.az

  tags = { Name = "${var.project_name}-private-subnet" }
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = { Name = "${var.project_name}-nat-eip" }

  depends_on = [aws_internet_gateway.igw]
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id

  tags = { Name = "${var.project_name}-nat" }

  depends_on = [aws_internet_gateway.igw]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.project_name}-public-rt" }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }

  tags = { Name = "${var.project_name}-private-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

############################################
# SSH key pair (generated, written to ./<project>-key.pem)
############################################
resource "tls_private_key" "ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "main" {
  key_name   = "${var.project_name}-key"
  public_key = tls_private_key.ssh.public_key_openssh
}

resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.ssh.private_key_pem
  filename        = "${path.module}/${var.project_name}-key.pem"
  file_permission = "0400"
}

############################################
# Security groups (rules are separate resources to avoid cycles)
############################################
resource "aws_security_group" "jump" {
  name        = "${var.project_name}-jump-sg"
  description = "Jump server: SSH and forwarded NodePorts from admin only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project_name}-jump-sg" }
}

resource "aws_security_group" "backend" {
  name        = "${var.project_name}-backend-sg"
  description = "Kubernetes backend VM: reachable only from the jump server"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project_name}-backend-sg" }
}

# --- jump server rules
resource "aws_vpc_security_group_ingress_rule" "jump_ssh" {
  security_group_id = aws_security_group.jump.id
  description       = "SSH from admin"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "jump_nodeports" {
  for_each = local.node_ports

  security_group_id = aws_security_group.jump.id
  description       = "${each.key} (forwarded to backend) from admin"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}

resource "aws_vpc_security_group_ingress_rule" "jump_node_exporter" {
  security_group_id            = aws_security_group.jump.id
  description                  = "Prometheus (backend) scrapes node_exporter on jump server"
  referenced_security_group_id = aws_security_group.backend.id
  ip_protocol                  = "tcp"
  from_port                    = 9100
  to_port                      = 9100
}

resource "aws_vpc_security_group_egress_rule" "jump_all" {
  security_group_id = aws_security_group.jump.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- backend rules
resource "aws_vpc_security_group_ingress_rule" "backend_ssh" {
  security_group_id            = aws_security_group.backend.id
  description                  = "SSH from jump server"
  referenced_security_group_id = aws_security_group.jump.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "backend_kube_api" {
  security_group_id            = aws_security_group.backend.id
  description                  = "Kubernetes API from jump server"
  referenced_security_group_id = aws_security_group.jump.id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
}

resource "aws_vpc_security_group_ingress_rule" "backend_nodeports" {
  security_group_id            = aws_security_group.backend.id
  description                  = "NodePort range from jump server"
  referenced_security_group_id = aws_security_group.jump.id
  ip_protocol                  = "tcp"
  from_port                    = 30000
  to_port                      = 32767
}

resource "aws_vpc_security_group_ingress_rule" "backend_self" {
  security_group_id            = aws_security_group.backend.id
  description                  = "Node-to-node traffic"
  referenced_security_group_id = aws_security_group.backend.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_egress_rule" "backend_all" {
  security_group_id = aws_security_group.backend.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

############################################
# EC2: jump server (public subnet)
############################################
resource "aws_instance" "jump" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.jump_instance_type
  subnet_id              = aws_subnet.public.id
  private_ip             = local.jump_private_ip
  key_name               = aws_key_pair.main.key_name
  vpc_security_group_ids = [aws_security_group.jump.id]

  user_data = templatefile("${path.module}/user_data/jump.sh.tftpl", {
    backend_ip = local.backend_private_ip
    ports      = values(local.node_ports)
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 10
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.project_name}-jump-server" }
}

############################################
# EC2: backend VM with self-managed Kubernetes (private subnet)
############################################
resource "aws_instance" "backend" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.backend_instance_type
  subnet_id              = aws_subnet.private.id
  private_ip             = local.backend_private_ip
  key_name               = aws_key_pair.main.key_name
  vpc_security_group_ids = [aws_security_group.backend.id]

  user_data = templatefile("${path.module}/user_data/k8s_backend.sh.tftpl", {
    k8s_minor    = var.kubernetes_minor_version
    git_repo_url = var.git_repo_url
    git_revision = var.git_revision
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = var.backend_volume_size
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "${var.project_name}-k8s-backend" }

  # Needs internet (via NAT) to install packages during first boot
  depends_on = [aws_route_table_association.private, aws_nat_gateway.nat]
}
