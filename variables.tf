variable "instance_type" {
  description = "Default instance type for non-EKS EC2 instances"
  type        = string
  default     = "t3.micro"
}

variable "key_name" {
  description = "EC2 Keypair name"
  type        = string
  default     = "EC2-Keypair"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "ses_sender" {
  description = ""
  type        = string
  default     = "562196@student.fontys.nl"
}
