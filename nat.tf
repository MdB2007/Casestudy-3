# =========================
# NAT Instance
# =========================
resource "aws_instance" "nat_instance" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = "t3.nano"
  subnet_id                   = aws_subnet.public_subnet_a.id
  associate_public_ip_address = true
  key_name                    = var.key_name
  source_dest_check           = false
  vpc_security_group_ids      = [aws_security_group.nat_instance_sg.id]

  user_data = <<-EOF
    #!/bin/bash
    set -eux

    # Update en install dependencies
    apt-get update -y
    apt-get install -y iptables-persistent

    # Enable IP forwarding
    sysctl -w net.ipv4.ip_forward=1

    # Configure NAT
    iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
    netfilter-persistent save
    systemctl enable netfilter-persistent
    systemctl start netfilter-persistent
  EOF

  tags = {
    Name = "nat-instance"
  }
}

# =========================
# Elastic IP voor NAT Gateway
# =========================
resource "aws_eip" "nat" {
  tags = { Name = "nat-eip" }
}

# =========================
# NAT Gateway in Public Subnet A
# =========================
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public_subnet_a.id
  tags = { Name = "nat-gateway" }

  depends_on = [aws_internet_gateway.main_igw]
}

# =========================
# Private Route Table
# =========================
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main_vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }

  tags = { Name = "private-rt" }
}

# =========================
# Associaties voor private subnets
# =========================
resource "aws_route_table_association" "private_a" {
  subnet_id      = aws_subnet.private_subnet_a.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_b" {
  subnet_id      = aws_subnet.private_subnet_b.id
  route_table_id = aws_route_table.private.id
}