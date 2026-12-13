variable "image_tag" {
  type = string
}

data "aws_caller_identity" "me" {}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

locals {
  ecr    = "${data.aws_caller_identity.me.account_id}.dkr.ecr.eu-north-1.amazonaws.com/retail-store"
  region = "eu-north-1"

  services = {
    ui = {
      cpu    = 512
      memory = 1024
      env = {
        RETAIL_UI_ENDPOINTS_CATALOG  = "http://catalog.retail.local:8080"
        RETAIL_UI_ENDPOINTS_CARTS    = "http://cart.retail.local:8080"
        RETAIL_UI_ENDPOINTS_ORDERS   = "http://orders.retail.local:8080"
        RETAIL_UI_ENDPOINTS_CHECKOUT = "http://checkout.retail.local:8080"
      }
      secrets = {}
    }

    catalog = {
      cpu    = 256
      memory = 512
      env = {
        RETAIL_CATALOG_PERSISTENCE_PROVIDER = "mysql"
        RETAIL_CATALOG_PERSISTENCE_ENDPOINT = aws_db_instance.catalog.endpoint
        RETAIL_CATALOG_PERSISTENCE_DB_NAME  = "catalog"
        RETAIL_CATALOG_PERSISTENCE_USER     = "catalog"
      }
      secrets = {
        RETAIL_CATALOG_PERSISTENCE_PASSWORD = "${aws_db_instance.catalog.master_user_secret[0].secret_arn}:password::"
      }
    }

    cart = {
      cpu    = 512
      memory = 1024
      env = {
        AWS_REGION                                    = local.region
        RETAIL_CART_PERSISTENCE_PROVIDER              = "dynamodb"
        RETAIL_CART_PERSISTENCE_DYNAMODB_TABLE_NAME   = aws_dynamodb_table.carts.name
        RETAIL_CART_PERSISTENCE_DYNAMODB_CREATE_TABLE = "false"
      }
      secrets = {}
    }

    orders = {
      cpu    = 512
      memory = 1024
      env = {
        AWS_REGION                                  = local.region
        RETAIL_ORDERS_PERSISTENCE_PROVIDER          = "postgres"
        RETAIL_ORDERS_PERSISTENCE_POSTGRES_ENDPOINT = aws_db_instance.orders.endpoint
        RETAIL_ORDERS_PERSISTENCE_POSTGRES_NAME     = "orders"
        RETAIL_ORDERS_PERSISTENCE_POSTGRES_USERNAME = "orders"
        RETAIL_ORDERS_MESSAGING_PROVIDER            = "sqs"
        RETAIL_ORDERS_MESSAGING_SQS_TOPIC           = aws_sqs_queue.orders.name
      }
      secrets = {
        RETAIL_ORDERS_PERSISTENCE_POSTGRES_PASSWORD = "${aws_db_instance.orders.master_user_secret[0].secret_arn}:password::"
      }
    }

    checkout = {
      cpu    = 256
      memory = 512
      env = {
        RETAIL_CHECKOUT_PERSISTENCE_PROVIDER  = "redis"
        RETAIL_CHECKOUT_PERSISTENCE_REDIS_URL = "redis://${aws_elasticache_cluster.checkout.cache_nodes[0].address}:6379"
        RETAIL_CHECKOUT_ENDPOINTS_ORDERS      = "http://orders.retail.local:8080"
      }
      secrets = {}
    }
  }
}

# ---------- Cluster, logs, service discovery ----------
resource "aws_ecs_cluster" "main" {
  name = "retail-store"
}

resource "aws_cloudwatch_log_group" "svc" {
  for_each          = local.services
  name              = "/ecs/retail-store/${each.key}"
  retention_in_days = 7
}

resource "aws_service_discovery_private_dns_namespace" "main" {
  name = "retail.local"
  vpc  = data.aws_vpc.default.id
}

resource "aws_service_discovery_service" "svc" {
  for_each = local.services
  name     = each.key

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id
    dns_records {
      type = "A"
      ttl  = 10
    }
  }
}

# ---------- IAM: execution role (pull images, write logs, read DB secrets) ----------
resource "aws_iam_role" "exec" {
  name = "retail-store-ecs-exec"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "exec" {
  role       = aws_iam_role.exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Only the two database secrets, nothing else
resource "aws_iam_role_policy" "exec_secrets" {
  name = "read-db-secrets"
  role = aws_iam_role.exec.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue"]
      Resource = [
        aws_db_instance.catalog.master_user_secret[0].secret_arn,
        aws_db_instance.orders.master_user_secret[0].secret_arn
      ]
    }]
  })
}

# ---------- IAM: task roles (only cart and orders call AWS APIs) ----------
resource "aws_iam_role" "task" {
  for_each = toset(["cart", "orders"])
  name     = "retail-store-${each.key}-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "cart_dynamodb" {
  name = "carts-table-access"
  role = aws_iam_role.task["cart"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:UpdateItem",
        "dynamodb:DeleteItem",
        "dynamodb:BatchGetItem",
        "dynamodb:BatchWriteItem",
        "dynamodb:Query",
        "dynamodb:Scan",
        "dynamodb:DescribeTable"
      ]
      Resource = [
        aws_dynamodb_table.carts.arn,
        "${aws_dynamodb_table.carts.arn}/index/*"
      ]
    }]
  })
}

resource "aws_iam_role_policy" "orders_sqs" {
  name = "orders-queue-access"
  role = aws_iam_role.task["orders"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "sqs:SendMessage",
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage",
        "sqs:GetQueueUrl",
        "sqs:GetQueueAttributes"
      ]
      Resource = aws_sqs_queue.orders.arn
    }]
  })
}

# ---------- Security groups ----------
resource "aws_security_group" "alb" {
  name   = "retail-store-alb"
  vpc_id = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "tasks" {
  name   = "retail-store-tasks"
  vpc_id = data.aws_vpc.default.id

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  ingress {
    from_port = 8080
    to_port   = 8080
    protocol  = "tcp"
    self      = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------- Load balancer (ui only) ----------
resource "aws_lb" "main" {
  name               = "retail-store"
  load_balancer_type = "application"
  subnets            = data.aws_subnets.default.ids
  security_groups    = [aws_security_group.alb.id]
}

resource "aws_lb_target_group" "ui" {
  name        = "retail-store-ui"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = data.aws_vpc.default.id

  health_check {
    path    = "/actuator/health"
    matcher = "200"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ui.arn
  }
}

# ---------- Task definitions and services ----------
resource "aws_ecs_task_definition" "svc" {
  for_each                 = local.services
  family                   = "retail-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = each.value.cpu
  memory                   = each.value.memory
  execution_role_arn       = aws_iam_role.exec.arn
  task_role_arn            = try(aws_iam_role.task[each.key].arn, null)

  container_definitions = jsonencode([{
    name         = each.key
    image        = "${local.ecr}/${each.key}:${var.image_tag}"
    essential    = true
    portMappings = [{ containerPort = 8080, protocol = "tcp" }]
    environment  = [for k, v in each.value.env : { name = k, value = v }]
    secrets      = [for k, v in each.value.secrets : { name = k, valueFrom = v }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.svc[each.key].name
        "awslogs-region"        = local.region
        "awslogs-stream-prefix" = each.key
      }
    }
  }])
}

resource "aws_ecs_service" "svc" {
  for_each        = local.services
  name            = each.key
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.svc[each.key].arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
    security_groups  = [aws_security_group.tasks.id]
    assign_public_ip = true
  }

  service_registries {
    registry_arn = aws_service_discovery_service.svc[each.key].arn
  }

  dynamic "load_balancer" {
    for_each = each.key == "ui" ? [1] : []
    content {
      target_group_arn = aws_lb_target_group.ui.arn
      container_name   = "ui"
      container_port   = 8080
    }
  }

  depends_on = [aws_lb_listener.http]
}

output "store_url" {
  value = "http://${aws_lb.main.dns_name}"
}