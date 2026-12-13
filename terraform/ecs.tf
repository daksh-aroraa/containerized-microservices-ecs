
variable "image_tag" {
  default = "v1"
}

locals {
  svc = {
    users = {
      port     = 5000
      health   = "/users/health"
      path     = "/users"
      priority = 10
    }

    products = {
      port     = 5000
      health   = "/products/health"
      path     = "/products"
      priority = 20
    }

    orders = {
      port     = 5000
      health   = "/orders/health"
      path     = "/orders"
      priority = 30
    }

    frontend = {
      port     = 8080
      health   = "/"
      path     = null
      priority = null
    }
  }

  data_svcs = toset(["users", "products", "orders"])

  env = {
    users = [
      { name = "TABLE_NAME", value = aws_dynamodb_table.t["users"].name },
      { name = "AWS_REGION", value = var.region }
    ]

    products = [
      { name = "TABLE_NAME", value = aws_dynamodb_table.t["products"].name },
      { name = "AWS_REGION", value = var.region }
    ]

    orders = [
      { name = "TABLE_NAME", value = aws_dynamodb_table.t["orders"].name },
      { name = "AWS_REGION", value = var.region },
      { name = "USERS_URL", value = "http://users:5000" },
      { name = "PRODUCTS_URL", value = "http://products:5000" }
    ]

    frontend = []
  }
}

# DynamoDB tables
resource "aws_dynamodb_table" "t" {
  for_each     = local.data_svcs
  name         = "${local.name}-${each.key}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = false
  }
}

# DynamoDB Gateway VPC Endpoint
resource "aws_vpc_endpoint" "dynamodb" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${var.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc.private_route_table_ids
}



# ---------- IAM ----------

# Trust policy: allow ECS tasks to assume these roles
data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# Execution role
resource "aws_iam_role" "exec" {
  name               = "${local.name}-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

# Allow ECS to pull ECR images and send CloudWatch logs
resource "aws_iam_role_policy_attachment" "exec" {
  role = aws_iam_role.exec.name

  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Task roles: one for each backend service
resource "aws_iam_role" "task" {
  for_each = local.data_svcs

  name               = "${local.name}-${each.key}-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

# Give each service access only to its own DynamoDB table
resource "aws_iam_role_policy" "ddb" {
  for_each = local.data_svcs

  name = "dynamodb-access"
  role = aws_iam_role.task[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Action = [
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:Scan"
      ]

      Resource = aws_dynamodb_table.t[each.key].arn
    }]
  })
}





# ---------- Security Groups ----------

# ALB Security Group
resource "aws_security_group" "alb" {
  name   = "${local.name}-alb"
  vpc_id = module.vpc.vpc_id

  # Allow HTTP traffic from the internet
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Allow outbound traffic to ECS tasks
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ECS Tasks Security Group
resource "aws_security_group" "tasks" {
  name   = "${local.name}-tasks"
  vpc_id = module.vpc.vpc_id

  # Allow ALB to access backend containers
  ingress {
    from_port       = 5000
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Allow ALB to access frontend container
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Allow communication between ECS tasks
  ingress {
    from_port = 5000
    to_port   = 5000
    protocol  = "tcp"
    self      = true
  }

  # Allow outbound traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}




# Application Load Balancer
resource "aws_lb" "app" {
  name               = "${local.name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = module.vpc.public_subnets
}

# Target groups for all four services
resource "aws_lb_target_group" "svc" {
  for_each = local.svc

  name        = "${local.name}-${each.key}"
  port        = each.value.port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = module.vpc.vpc_id

  health_check {
    path                = each.value.health
    matcher             = "200"
    interval            = 30
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

# HTTP listener
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.svc["frontend"].arn
  }
}

# Path-based routing rules
resource "aws_lb_listener_rule" "path" {
  for_each = {
    for k, v in local.svc : k => v if v.path != null
  }

  listener_arn = aws_lb_listener.http.arn
  priority     = each.value.priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.svc[each.key].arn
  }

  condition {
    path_pattern {
      values = [each.value.path, "${each.value.path}/*"]
    }
  }
}


resource "aws_ecs_cluster" "main" {
  name = "${local.name}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}


resource "aws_cloudwatch_log_group" "svc" {
  for_each = local.svc

  name              = "/ecs/${local.name}/${each.key}"
  retention_in_days = 7
}



resource "aws_ecs_task_definition" "svc" {
  for_each = local.svc

  family                   = "${local.name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"

  cpu    = 512
  memory = 1024

  execution_role_arn = aws_iam_role.exec.arn
  task_role_arn      = try(aws_iam_role.task[each.key].arn, null)

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name      = each.key
      image     = "${aws_ecr_repository.svc[each.key].repository_url}:${var.image_tag}"
      essential = true

      portMappings = [
        {
          containerPort = each.value.port
          protocol      = "tcp"
          name          = "http"
        }
      ]

      environment = local.env[each.key]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.svc[each.key].name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "ecs"
        }
      }
    }
  ])
}


resource "aws_service_discovery_http_namespace" "main" {
  name = "${local.name}-namespace"
}

resource "aws_ecs_service" "svc" {
  for_each = local.svc

  name            = "${local.name}-${each.key}"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.svc[each.key].arn
  desired_count   = 1
  launch_type     = "FARGATE"

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = module.vpc.private_subnets
    security_groups  = [aws_security_group.tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.svc[each.key].arn
    container_name   = each.key
    container_port   = each.value.port
  }

  service_connect_configuration {
    enabled   = true
    namespace = aws_service_discovery_http_namespace.main.arn

    dynamic "service" {
      for_each = contains(["users", "products"], each.key) ? [each.key] : []

      content {
        port_name      = "http"
        discovery_name = service.value

        client_alias {
          dns_name = service.value
          port     = 5000
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [desired_count]
  }

  depends_on = [
    aws_lb_listener.http,
    aws_lb_listener_rule.path,
    aws_iam_role_policy_attachment.exec
  ]
}