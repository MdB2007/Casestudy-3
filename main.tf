terraform {
  required_version = ">= 1.3.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.2"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

data "aws_caller_identity" "current" {}

#aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin 427521931239.dkr.ecr.eu-central-1.amazonaws.com
#aws eks update-kubeconfig --name main-eks-cluster  --region eu-central-1
#kubectl get svc hr-frontend-svc
#scp -i EC2-Keypair.pem ubuntu@$(terraform output -raw openvpn_a_ip):/home/ubuntu/client_a.ovpn ./client_a.ovpn
