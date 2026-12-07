# ---------- Data layer: RDS (MySQL + PostgreSQL), ElastiCache Redis, DynamoDB, SQS ----------

# Security group: only the ECS tasks can reach the data stores
resource "aws_security_group" "data" {
  name   = "retail-store-data"
  vpc_id = data.aws_vpc.default.id

  ingress {
    description     = "MySQL from tasks"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.tasks.id]
  }

  ingress {
    description     = "PostgreSQL from tasks"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.tasks.id]
  }

  ingress {
    description     = "Redis from tasks"
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [aws_security_group.tasks.id]
  }
}

resource "aws_db_subnet_group" "main" {
  name       = "retail-store"
  subnet_ids = data.aws_subnets.default.ids
}

# ---------- catalog: RDS MySQL ----------
# manage_master_user_password = true: RDS creates and stores the password in
# Secrets Manager, so no password appears in the code or in Terraform state.
resource "aws_db_instance" "catalog" {
  identifier                  = "retail-store-catalog"
  engine                      = "mysql"
  engine_version              = "8.0"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  db_name                     = "catalog"
  username                    = "catalog"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.main.name
  vpc_security_group_ids      = [aws_security_group.data.id]
  publicly_accessible         = false
  backup_retention_period     = 0
  skip_final_snapshot         = true
  apply_immediately           = true
}

# ---------- orders: RDS PostgreSQL ----------
resource "aws_db_instance" "orders" {
  identifier                  = "retail-store-orders"
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  db_name                     = "orders"
  username                    = "orders"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.main.name
  vpc_security_group_ids      = [aws_security_group.data.id]
  publicly_accessible         = false
  backup_retention_period     = 0
  skip_final_snapshot         = true
  apply_immediately           = true
}

# ---------- checkout: ElastiCache Redis ----------
resource "aws_elasticache_subnet_group" "main" {
  name       = "retail-store"
  subnet_ids = data.aws_subnets.default.ids
}

resource "aws_elasticache_cluster" "checkout" {
  cluster_id         = "retail-store-checkout"
  engine             = "redis"
  node_type          = "cache.t4g.micro"
  num_cache_nodes    = 1
  port               = 6379
  subnet_group_name  = aws_elasticache_subnet_group.main.name
  security_group_ids = [aws_security_group.data.id]
}

# ---------- cart: DynamoDB ----------
resource "aws_dynamodb_table" "carts" {
  name         = "retail-store-carts"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  global_secondary_index {
    name            = "idx_global_customerId"
    hash_key        = "customerId"
    projection_type = "ALL"
  }
}

# ---------- orders: SQS queue for order events ----------
resource "aws_sqs_queue" "orders" {
  name = "retail-store-orders"
}

# ---------- Outputs ----------
output "catalog_db_endpoint" {
  value = aws_db_instance.catalog.endpoint
}

output "orders_db_endpoint" {
  value = aws_db_instance.orders.endpoint
}

output "redis_endpoint" {
  value = aws_elasticache_cluster.checkout.cache_nodes[0].address
}

output "carts_table" {
  value = aws_dynamodb_table.carts.name
}

output "orders_queue_url" {
  value = aws_sqs_queue.orders.url
}