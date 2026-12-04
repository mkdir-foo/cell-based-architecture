terraform {
  required_version = ">= 1.10"

  backend "s3" {
    bucket       = "sandbox-tf-state-575528165388-us-east-1-an"
    key          = "sandbox/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
