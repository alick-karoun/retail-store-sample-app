locals {
  github_repo = "alick-karoun/retail-store-sample-app"
}

# Lets GitHub Actions log in to AWS without stored keys
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# Role for CI: can only push to the 5 ECR repos, only from main
resource "aws_iam_role" "ecr_push" {
  name = "github-ecr-push"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:alick-karoun@144825686/retail-store-sample-app@1476493269:ref:refs/heads/main"
        }
      }
    }]
  })
}

data "aws_caller_identity" "me" {}

resource "aws_iam_role_policy" "ecr_push" {
  role = aws_iam_role.ecr_push.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:BatchGetImage"
        ]
        Resource = "arn:aws:ecr:eu-north-1:${data.aws_caller_identity.me.account_id}:repository/retail-store/*"
      }
    ]
  })
}

output "ecr_push_role_arn" {
  value = aws_iam_role.ecr_push.arn
}