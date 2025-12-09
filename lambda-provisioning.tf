# lambda-provisioning.tf
resource "random_pet" "suffix" { length = 2 }

resource "aws_s3_bucket" "lambda_bucket" {
  bucket = "hr-provision-lambdas-${random_pet.suffix.id}"
}

# Let op: het pad/provision zip moet bestaan (lokale file)
resource "aws_s3_object" "lambda_zip" {
  bucket = aws_s3_bucket.lambda_bucket.bucket
  key    = "provision_lambda.zip"
  source = "provision_lambda.zip"
  etag   = filemd5("provision_lambda.zip")
}

# Lambda function
resource "aws_lambda_function" "provision_lambda" {
  function_name = "provision-lambda-${random_pet.suffix.id}"
  runtime       = "python3.11"
  handler       = "provision_lambda.lambda_handler" # bestand: provision_lambda.py
  role          = aws_iam_role.lambda_role.arn

  s3_bucket = aws_s3_bucket.lambda_bucket.bucket
  s3_key    = aws_s3_object.lambda_zip.key

  timeout = 900  

  environment {
    variables = {
      DYNAMODB_TABLE   = aws_dynamodb_table.employees.name
      SES_SENDER       = var.ses_sender
      INSTANCE_PROFILE = aws_iam_instance_profile.ec2_instance_profile.name
      SUBNET_ID        = aws_subnet.private_subnet_a.id
      SECURITY_GROUP   = aws_security_group.private_instances_sg.id
      AMI_ID           = data.aws_ami.ubuntu.id
    }
  }

  tags = { Name = "provision-lambda" }

  depends_on = [
    aws_iam_role_policy.lambda_provisioning_policy,
    aws_iam_instance_profile.ec2_instance_profile
  ]
}

# Event bus
resource "aws_cloudwatch_event_bus" "hr_event_bus" {
  name = "hr-event-bus"
}

# Rule: verwacht events met detail-type; payload moet detail.action bevatten
resource "aws_cloudwatch_event_rule" "employee_events" {
  name           = "employee-lifecycle-rule-${random_pet.suffix.id}"
  description    = "Route employee lifecycle events to provisioning lambda"
  event_bus_name = aws_cloudwatch_event_bus.hr_event_bus.name

  event_pattern = jsonencode({
    "source": ["hr.backend"],
    "detail-type": ["vm.provision", "vm.deprovision"]
  })
}

resource "aws_cloudwatch_event_target" "employee_to_lambda" {
  rule           = aws_cloudwatch_event_rule.employee_events.name
  target_id      = "provisionLambda"
  arn            = aws_lambda_function.provision_lambda.arn
  event_bus_name = aws_cloudwatch_event_bus.hr_event_bus.name
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.provision_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.employee_events.arn
}
