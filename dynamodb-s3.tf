# =========================
# Random suffix voor S3 buckets
# =========================
resource "random_id" "suffix" {
  byte_length = 4
}

# =========================
# S3 Bucket voor CSV
# =========================
resource "aws_s3_bucket" "employee_csv" {
  bucket = "employee-csv-${random_id.suffix.hex}"
}

# =========================
# CSV uploaden vanuit lokale directory
# =========================
resource "aws_s3_object" "employee_csv_file" {
  bucket = aws_s3_bucket.employee_csv.bucket
  key    = "employees.csv"
  source = "${path.module}/employees.csv"
}

# =========================
# DynamoDB Tabel
# =========================
resource "aws_dynamodb_table" "employees" {
  name         = "EmployeeTable"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "ID"

  attribute {
    name = "ID"
    type = "S"
  }

  attribute {
    name = "Department"
    type = "S"
  }

  global_secondary_index {
    name            = "DepartmentIndex"
    hash_key        = "Department"
    projection_type = "ALL"
  }

  tags = {
    Environment = "Dev"
  }
}

# =========================
# S3 Bucket voor Grafana 
# ========================
resource "aws_s3_bucket" "grafana_config" {
  bucket = "grafana-config-${random_id.suffix.hex}"
}

resource "aws_s3_object" "grafana_dashboard" {
  bucket       = aws_s3_bucket.grafana_config.bucket
  key          = "dashboards/cloudwatch_dashboard.json"
  source       = "${path.module}/grafana_dashboard.json"
  content_type = "application/json"
}