provider "aws" {
  region  = "us-west-1"       # 👈 Adjust if you're using a different region
  profile = "default"         # 👈 Replace with your named profile if using one
}

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  required_version = ">= 1.3.0"
}
