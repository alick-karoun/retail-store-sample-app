locals {
  github_trust = jsonencode({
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

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# ---------- CI role: push images only ----------
resource "aws_iam_role" "ecr_push" {
  name               = "github-ecr-push"
  assume_role_policy = local.github_trust
}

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
        Resource = "arn:aws:ecr:${var.region}:${data.aws_caller_identity.me.account_id}:repository/${var.project}/*"
      }
    ]
  })
}

# ---------- CD role: runs terraform for envs/dev ----------
resource "aws_iam_role" "tf_deploy" {
  name               = "github-terraform-deploy"
  assume_role_policy = local.github_trust
}

# Everything except IAM...
resource "aws_iam_role_policy_attachment" "tf_deploy_power" {
  role       = aws_iam_role.tf_deploy.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

# ...and IAM only for roles named retail-store-*
resource "aws_iam_role_policy" "tf_deploy_iam" {
  name = "manage-retail-store-roles"
  role = aws_iam_role.tf_deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:DeleteRole", "iam:GetRole",
          "iam:UpdateAssumeRolePolicy", "iam:PassRole",
          "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy",
          "iam:ListRolePolicies", "iam:AttachRolePolicy", "iam:DetachRolePolicy",
          "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
          "iam:TagRole", "iam:UntagRole"
        ]
        Resource = "arn:aws:iam::${data.aws_caller_identity.me.account_id}:role/${var.project}-*"
      },
      {
        Effect   = "Allow"
        Action   = "iam:CreateServiceLinkedRole"
        Resource = "*"
      }
    ]
  })
}

output "ecr_push_role_arn" {
  value = aws_iam_role.ecr_push.arn
}

output "tf_deploy_role_arn" {
  value = aws_iam_role.tf_deploy.arn
}