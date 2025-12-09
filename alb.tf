# =====================================
# Application Load Balancer for Grafana
# =====================================

resource "aws_lb" "grafana_alb" {
  name               = "grafana-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = [
    aws_subnet.public_subnet_a.id,
    aws_subnet.public_subnet_b.id
  ]

  enable_deletion_protection = false

  tags = {
    Name = "grafana-alb"
  }
}

# =====================================
# Target Group for Grafana Instances
# =====================================

resource "aws_lb_target_group" "grafana_tg" {
  name     = "grafana-target-group"
  port     = 3000
  protocol = "HTTP"
  vpc_id   = aws_vpc.main_vpc.id

  health_check {
    path                = "/login"
    protocol            = "HTTP"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
  }

  tags = {
    Name = "grafana-tg"
  }
}

# =====================================
# Target Group Attachments
# =====================================

resource "aws_lb_target_group_attachment" "grafana_target_a" {
  target_group_arn = aws_lb_target_group.grafana_tg.arn
  target_id        = aws_instance.ec2_instance_a.id
  port             = 3000
}

resource "aws_lb_target_group_attachment" "grafana_target_b" {
  target_group_arn = aws_lb_target_group.grafana_tg.arn
  target_id        = aws_instance.ec2_instance_b.id
  port             = 3000
}

# =====================================
# HTTP Listener
# =====================================

resource "aws_lb_listener" "grafana_listener_http" {
  load_balancer_arn = aws_lb.grafana_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.grafana_tg.arn
  }
}

