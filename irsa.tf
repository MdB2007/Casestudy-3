# irsa.tf - IRSA roles/policies for backend & frontend


data "aws_iam_openid_connect_provider" "eks_oidc_data" {
  arn = aws_iam_openid_connect_provider.eks_oidc.arn
}

# -------------------------
# Backend IRSA (hr-backend-sa)
# -------------------------
data "aws_iam_policy_document" "irsa_assume_role_backend" {
  statement {
    effect = "Allow"

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks_oidc.arn]
    }

    condition {
      test     = "StringEquals"
      # sub claim must match the service account (namespace:name)
      variable = "${replace(aws_iam_openid_connect_provider.eks_oidc.url, "https://", "")}:sub"
      values   = ["system:serviceaccount:default:hr-backend-sa"]
    }

    actions = ["sts:AssumeRoleWithWebIdentity"]
  }
}

resource "aws_iam_role" "hr_backend_irsa_role" {
  name               = "hr-backend-irsa-role"
  assume_role_policy = data.aws_iam_policy_document.irsa_assume_role_backend.json
  tags = {
    "ManagedBy" = "terraform"
    "RoleFor"   = "hr-backend"
  }
}

resource "aws_iam_role_policy" "hr_backend_policy" {
  name = "hr-backend-policy"
  role = aws_iam_role.hr_backend_irsa_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [

      # DynamoDB access (scoped to the employees table)
      {
        Effect = "Allow",
        Action = [
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:GetItem",
          "dynamodb:Scan",
          "dynamodb:Query",
          "dynamodb:DeleteItem"
        ],
        Resource = aws_dynamodb_table.employees.arn
      },

      # EventBridge: put events 
      {
        Effect = "Allow",
        Action = [
          "events:PutEvents",
          "events:PutRule",
          "events:PutTargets",
          "events:DescribeRule",
          "events:DeleteRule",
          "events:RemoveTargets"
        ],
        Resource = "*"
      },

      # SES - if you send emails
      {
        Effect = "Allow",
        Action = [
          "ses:SendEmail",
          "ses:SendRawEmail"
        ],
        Resource = "*"
      },

      # CloudWatch logs
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "*"
      }

    ]
  })
}

# -------------------------
# Frontend IRSA (hr-frontend-sa)
# -------------------------
data "aws_iam_policy_document" "irsa_assume_role_frontend" {
  statement {
    effect = "Allow"

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks_oidc.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(aws_iam_openid_connect_provider.eks_oidc.url, "https://", "")}:sub"
      values   = ["system:serviceaccount:default:hr-frontend-sa"]
    }

    actions = ["sts:AssumeRoleWithWebIdentity"]
  }
}

resource "aws_iam_role" "hr_frontend_irsa_role" {
  name               = "hr-frontend-irsa-role"
  assume_role_policy = data.aws_iam_policy_document.irsa_assume_role_frontend.json
  tags = {
    "ManagedBy" = "terraform"
    "RoleFor"   = "hr-frontend"
  }
}

resource "aws_iam_role_policy" "hr_frontend_policy" {
  name = "hr-frontend-policy"
  role = aws_iam_role.hr_frontend_irsa_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Frontend only needs read access to DynamoDB
      {
        Effect = "Allow",
        Action = [
          "dynamodb:GetItem",
          "dynamodb:Scan",
          "dynamodb:Query",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem"
        ],
        Resource = aws_dynamodb_table.employees.arn
      },

      # CloudWatch logs for frontend
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "*"
      }

    ]
  })
}