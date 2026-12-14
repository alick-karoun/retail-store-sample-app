# retail-store-sample-app on AWS

![CI](https://github.com/alick-karoun/retail-store-sample-app/actions/workflows/ci.yaml/badge.svg)
![CD](https://github.com/alick-karoun/retail-store-sample-app/actions/workflows/deploy.yaml/badge.svg)


*Demo environment. Torn down after grading to save costs.*


Fork of [aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app), deployed on **AWS ECS Fargate** with Terraform and GitHub Actions.

## What it is

Five microservices, each in `src/<service>/` with its own Dockerfile: `ui`, `catalog`, `cart`, `orders`, `checkout`.

## How it works

- **CI:** GitHub Actions builds all 5 images and pushes them to **ECR** (tagged with the commit SHA). Login uses **OIDC**, so there are no stored AWS keys.
- **Infra:** Terraform creates the ECS cluster, 5 Fargate services, an Application Load Balancer, Cloud Map service discovery and CloudWatch logs.
- **IAM:** the CI role can only push to `retail-store/*` repositories, and only from `main`.
- **Region:** `eu-north-1`

## Repo layout

```
.github/workflows/ci.yaml    build + push images
infra/bootstrap/             S3 state bucket, DynamoDB lock, ECR repos
infra/envs/dev/              OIDC role, ECS, ALB
src/                         the 5 services (unchanged from upstream)
```

## Run it

```bash
cd infra/bootstrap && terraform init && terraform apply     # once

# push to main, wait for CI, then get the image tag:
aws ecr describe-images --repository-name retail-store/ui --region eu-north-1 \
  --query "sort_by(imageDetails,&imagePushedAt)[-1].imageTags[0]" --output text

cd ../envs/dev && terraform init
terraform apply -var "image_tag=<TAG>"
terraform output store_url
```

## Screenshots

## The store

![Store](FrontPage.jpeg)
![Shop](Shop.jpeg)
![Checkout](Checkout.jpeg)
## ECS services (5 running)

![ECS services](ECS_cluster.jpeg)

# Load balancer
## the teraform push
![](LB_terraformapply.jpeg)

![ALB](ALB.jpeg)

## Target health

![](TG's.jpeg)

## ECR repositories and image
# the teraform push
![](img_on_terraform.jpeg)
![ECR repos](ui.jpeg)

## CloudWatch Logs
![](CloudWatch.jpeg)

## SQS
![](SQS.jpeg)

# IAM role for CI
## the teraform push
![..](IAM_push.jpeg)

![CI role](IAM_role.jpeg)

### the trust relationship:
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "ecs-tasks.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}


## Limitations

- Services use in-memory storage (data is lost on restart).
- HTTP only, default VPC, one task per service.

## Cleanup

```bash
cd infra/envs/dev && terraform destroy -var "image_tag=<TAG>"
```
