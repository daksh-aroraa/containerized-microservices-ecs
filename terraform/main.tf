terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
  backend "s3" {
    bucket       = "terraform-state-buckett-2026"
    key          = "ese/terraform.tfstate"
    region       = "ap-south-1"
    use_lockfile = true
    encrypt      = true
  }
}

variable "region" { default = "ap-south-1" }

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "ese-minishop", ManagedBy = "terraform" }
  }
}

locals {
  name     = "minishop"
  services = ["users", "products", "orders", "frontend"]
}

data "aws_availability_zones" "available" { state = "available" }

# ---------- Network ----------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${local.name}-vpc"
  cidr = "10.0.0.0/16"
  azs  = slice(data.aws_availability_zones.available.names, 0, 2)

  public_subnets  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnets = ["10.0.11.0/24", "10.0.12.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = true
}

# ---------- Container registry ----------
resource "aws_ecr_repository" "svc" {
  for_each             = toset(local.services)
  name                 = "${local.name}/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration { scan_on_push = true }
}