# =========================
# Variable
# =========================
variable "skip_create_existing_ecr" {
  type    = bool
  default = true
}


# =========================
# HR FRONTEND ECR
# =========================
resource "aws_ecr_repository" "hr_frontend" {
  count                = var.skip_create_existing_ecr ? 0 : 1
  name                 = "hr-frontend"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = false
  }

  lifecycle {
    ignore_changes = all
  }

  tags = {
    Name = "hr-frontend-repo"
  }
}


# =========================
# HR BACKEND ECR
# =========================
resource "aws_ecr_repository" "hr_backend" {
  count                = var.skip_create_existing_ecr ? 0 : 1
  name                 = "hr-backend"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = false
  }

  lifecycle {
    ignore_changes = all
  }

  tags = {
    Name = "hr-backend-repo"
  }
}