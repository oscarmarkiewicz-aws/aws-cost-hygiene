provider "aws" {
  region  = var.region
  profile = "default"

  default_tags {
    tags = {
      Project   = "aws-cost-hygiene"
      ManagedBy = "terraform"
    }
  }
}
