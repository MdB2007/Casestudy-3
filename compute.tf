# =========================
# AMI voor Ubuntu 22.04
# =========================
data "aws_ami" "ubuntu" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu*22.04*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  owners = ["099720109477"]
}

# =========================
# OpenVPN Instance A
# =========================
resource "aws_instance" "openvpn_instance_a" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public_subnet_a.id
  associate_public_ip_address = true
  key_name                    = var.key_name
  vpc_security_group_ids      = [aws_security_group.openvpn_sg.id]

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
  }

user_data = <<-EOT
#!/bin/bash
set -eux

# Systeem updaten
apt-get update -y
apt-get upgrade -y

# OpenVPN install script ophalen (laatste versie)
curl -O https://raw.githubusercontent.com/angristan/openvpn-install/a680d1f7e30ce2e476589f405c841f713b8d3b24/openvpn-install.sh
chmod +x openvpn-install.sh
chmod +x openvpn-install.sh

# Non-interactive installatie
AUTO_INSTALL=y ./openvpn-install.sh

# Eerste client profiel kopiëren naar home
cp /root/*.ovpn /home/ubuntu/client_a.ovpn
chown ubuntu:ubuntu /home/ubuntu/client_a.ovpn
chmod 644 /home/ubuntu/client_a.ovpn
  EOT

  tags = {
    Name = "OpenVPN Instance A"
    Use = "OpenVPN"
  }
}

# =========================
# OpenVPN Instance B
# =========================
# scp -i EC2-Keypair.pem ubuntu@$(terraform output -raw openvpn_b_ip):/home/ubuntu/client_b.ovpn ./client_b.ovpn
resource "aws_instance" "openvpn_instance_b" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public_subnet_b.id
  associate_public_ip_address = true
  key_name                    = var.key_name
  vpc_security_group_ids      = [aws_security_group.openvpn_sg.id]

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
  }

user_data = <<-EOT
  #!/bin/bash
  set -eux

  # Systeem updaten
  apt-get update -y
  apt-get upgrade -y

  # OpenVPN install script ophalen
  curl -O https://raw.githubusercontent.com/angristan/openvpn-install/a680d1f7e30ce2e476589f405c841f713b8d3b24/openvpn-install.sh
  chmod +x openvpn-install.sh

  # Non-interactive installatie
  AUTO_INSTALL=y ./openvpn-install.sh

  # Eerste client profiel kopiëren naar home
  cp /root/*.ovpn /home/ubuntu/client_b.ovpn
  chown ubuntu:ubuntu /home/ubuntu/client_b.ovpn
  chmod 644 /home/ubuntu/client_b.ovpn
  EOT

  tags = {
    Name = "OpenVPN Instance B"
    Use = "OpenVPN"
  }
}

# =========================
# Elastic IP's
# =========================
resource "aws_eip" "openvpn_a_eip" {
  instance = aws_instance.openvpn_instance_a.id
  tags = {
    Name = "OpenVPN A Elastic IP"
  }
}

resource "aws_eip" "openvpn_b_eip" {
  instance = aws_instance.openvpn_instance_b.id
  tags = {
    Name = "OpenVPN B Elastic IP"
  }
}

resource "aws_instance" "ec2_instance_a" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private_subnet_a.id
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.private_instances_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.grafana_instance_profile.name
  user_data = <<-EOF
  #!/bin/bash
  set -eux

  echo "127.0.0.1 $(hostname)" >> /etc/hosts

  # Basis installaties
  apt-get update -y
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ca-certificates curl gnupg lsb-release jq awscli docker.io

  systemctl enable docker
  systemctl restart docker
  usermod -aG docker ubuntu

  # Maak Grafana directories
  mkdir -p /etc/grafana/provisioning/datasources
  mkdir -p /etc/grafana/provisioning/dashboards
  mkdir -p /etc/grafana/dashboards
  mkdir -p /etc/grafana/data
  chown -R 472:472 /etc/grafana
  chmod -R 775 /etc/grafana

  # CloudWatch datasource
  cat <<EOD > /etc/grafana/provisioning/datasources/cloudwatch.yaml
  apiVersion: 1
  datasources:
    - name: CloudWatch
      type: cloudwatch
      access: proxy
      isDefault: true
      jsonData:
        authType: default
        defaultRegion: eu-central-1
  EOD

  # Dashboard provisioning
  cat <<EOD > /etc/grafana/provisioning/dashboards/dashboard.yaml
  apiVersion: 1
  providers:
    - name: 'default'
      orgId: 1
      folder: ''
      type: file
      disableDeletion: false
      updateIntervalSeconds: 30
      options:
        path: /etc/grafana/dashboards
  EOD

  # Download dashboard vanuit S3 (met IAM Role credentials)
  aws s3 cp s3://${aws_s3_bucket.grafana_config.bucket}/dashboards/cloudwatch_dashboard.json /etc/grafana/dashboards/cloudwatch_dashboard.json

  # Start Grafana container
  docker run -d --name grafana_a \
  -p 3000:3000 \
  -v /etc/grafana/provisioning:/etc/grafana/provisioning \
  -v /etc/grafana/dashboards:/etc/grafana/dashboards \
  -v /etc/grafana/data:/var/lib/grafana \
  -e "GF_SECURITY_ADMIN_USER=admin" \
  -e "GF_SECURITY_ADMIN_PASSWORD=admin" \
  -e "GF_AUTH_ANONYMOUS_ENABLED=true" \
  -e "GF_AUTH_ANONYMOUS_ORG_ROLE=Admin" \
  grafana/grafana-oss
  EOF

  tags = { 
    Name = "grafana-ec2-instance-a" 
    Use = "Grafana"
  }
}

resource "aws_instance" "ec2_instance_b" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private_subnet_b.id
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.private_instances_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.grafana_instance_profile.name
  user_data = <<-EOT
  #!/bin/bash
  set -eux

  echo "127.0.0.1 $(hostname)" >> /etc/hosts

  # Basis installaties
  apt-get update -y
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ca-certificates curl gnupg lsb-release jq awscli docker.io

  systemctl enable docker
  systemctl restart docker
  usermod -aG docker ubuntu

  # Maak Grafana directories
  mkdir -p /etc/grafana/provisioning/datasources
  mkdir -p /etc/grafana/provisioning/dashboards
  mkdir -p /etc/grafana/dashboards
  mkdir -p /etc/grafana/data
  chown -R 472:472 /etc/grafana
  chmod -R 775 /etc/grafana

  # CloudWatch datasource
  cat <<EOD > /etc/grafana/provisioning/datasources/cloudwatch.yaml
  apiVersion: 1
  datasources:
    - name: CloudWatch
      type: cloudwatch
      access: proxy
      isDefault: true
      jsonData:
        authType: default
        defaultRegion: eu-central-1
  EOD

  # Dashboard provisioning
  cat <<EOD > /etc/grafana/provisioning/dashboards/dashboard.yaml
  apiVersion: 1
  providers:
    - name: 'default'
      orgId: 1
      folder: ''
      type: file
      disableDeletion: false
      updateIntervalSeconds: 30
      options:
        path: /etc/grafana/dashboards
  EOD

  # Download dashboard vanuit S3 (met IAM Role credentials)
  aws s3 cp s3://${aws_s3_bucket.grafana_config.bucket}/dashboards/cloudwatch_dashboard.json /etc/grafana/dashboards/cloudwatch_dashboard.json

  # Start Grafana container
  docker run -d --name grafana_b \
    -p 3000:3000 \
    -v /etc/grafana/provisioning:/etc/grafana/provisioning \
    -v /etc/grafana/dashboards:/etc/grafana/dashboards \
    -v /etc/grafana/data:/var/lib/grafana \
    -e "GF_SECURITY_ADMIN_USER=admin" \
    -e "GF_SECURITY_ADMIN_PASSWORD=admin" \
    -e "GF_AUTH_ANONYMOUS_ENABLED=true" \
    -e "GF_AUTH_ANONYMOUS_ORG_ROLE=Admin" \
    grafana/grafana-oss
  EOT

  tags = { 
    Name = "grafana-ec2-instance-b" 
    Use = "Grafana"
    }
}


