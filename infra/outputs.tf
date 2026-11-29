output "cluster_name" {
  value = module.eks.cluster_name
}

output "aws_region" {
  value = var.aws_region
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_actions_deploy.arn
}

output "cart_irsa_role_arn" {
  value = aws_iam_role.cart_irsa.arn
}

output "dynamodb_carts_table" {
  value = aws_dynamodb_table.carts.name
}

output "ecr_repository_urls" {
  value = { for k, v in aws_ecr_repository.services : k => v.repository_url }
}
