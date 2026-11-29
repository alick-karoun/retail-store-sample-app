terraform {
  backend "s3" {
    bucket         = "retail-store-tfstate-489109585245"
    key            = "dev/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "retail-store-tflock"
    encrypt        = true
  }
}
