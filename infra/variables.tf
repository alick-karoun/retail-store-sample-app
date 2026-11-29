variable "aws_region" {
  description = "AWS region for VPC, EKS, ECR, and DynamoDB"
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Prefix used for naming resources"
  type        = string
  default     = "retail-store"
}

variable "kubernetes_version" {
  description = "Amazon EKS control plane version"
  type        = string
  default     = "1.33"
}

variable "node_instance_type" {
  description = "EC2 instance type for EKS managed node group"
  type        = string
  default     = "t3.medium"
}

variable "github_repo" {
  description = "GitHub repository in owner/repo format"
  type        = string
  default     = "alick-karoun/retail-store-sample-app"
}
