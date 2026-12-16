# Week 12 capstone: PropertyLite in production, all in Terraform.
provider "aws" { region = "us-east-1" }

locals {
  account = "785772044669"
  name    = "property-api"
}

# ---------- Network (Week 5) ----------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.8.1"
  name    = "training-vpc-tf"
  cidr    = "10.1.0.0/16"

  azs             = ["us-east-1a", "us-east-1b"]
  public_subnets  = ["10.1.1.0/24", "10.1.2.0/24"]
  private_subnets = ["10.1.101.0/24", "10.1.102.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = true
}

resource "aws_security_group" "alb" {
  name   = "property-alb-sg"
  vpc_id = module.vpc.vpc_id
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

resource "aws_security_group" "task" {
  name   = "property-task-sg"
  vpc_id = module.vpc.vpc_id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id] # only the ALB can reach the tasks
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------- Data (Week 4/7) ----------
resource "aws_dynamodb_table" "properties" {
  name         = "Properties"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "L_ListingID"
  attribute {
    name = "L_ListingID"
    type = "S"
  }
}

resource "aws_dynamodb_table_item" "seed" {
  for_each   = { for r in csvdecode(file("../propertylite/rets_property_sample.csv")) : r.L_ListingID => r }
  table_name = aws_dynamodb_table.properties.name
  hash_key   = aws_dynamodb_table.properties.hash_key
  item       = jsonencode({ for k, v in each.value : k => { S = v } })
}

# ---------- Secrets (depth item: Secrets Manager) ----------
resource "aws_secretsmanager_secret" "app" {
  name                    = "propertylite/config"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id     = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({ PROPERTIES_TABLE = aws_dynamodb_table.properties.name })
}

# ---------- Container registry + IAM ----------
resource "aws_ecr_repository" "app" {
  name         = local.name
  force_delete = true
}

resource "aws_iam_role" "ecs_execution" {
  name = "ecs-task-execution-role"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Execution role reads the secret when the task starts
resource "aws_iam_role_policy" "read_secret" {
  role = aws_iam_role.ecs_execution.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = aws_secretsmanager_secret.app.arn }]
  })
}

# Task role: the app itself can only read the Properties table
resource "aws_iam_role" "task" {
  name               = "property-api-task-role"
  assume_role_policy = aws_iam_role.ecs_execution.assume_role_policy
}

resource "aws_iam_role_policy" "task_dynamodb" {
  role = aws_iam_role.task.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["dynamodb:Scan", "dynamodb:GetItem"], Resource = aws_dynamodb_table.properties.arn }]
  })
}

# ---------- Compute (Week 9) behind ALB (Week 6) ----------
resource "aws_ecs_cluster" "training" {
  name = "training-cluster"
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/property-api"
  retention_in_days = 1
}

resource "aws_ecs_task_definition" "app" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.task.arn
  container_definitions = jsonencode([{
    name         = local.name
    image        = "${aws_ecr_repository.app.repository_url}:latest"
    essential    = true
    portMappings = [{ containerPort = 8080 }]
    environment  = [{ name = "AWS_DEFAULT_REGION", value = "us-east-1" }]
    secrets      = [{ name = "PROPERTIES_TABLE", valueFrom = "${aws_secretsmanager_secret.app.arn}:PROPERTIES_TABLE::" }]
    logConfiguration = {
      logDriver = "awslogs"
      options   = { awslogs-group = aws_cloudwatch_log_group.app.name, awslogs-region = "us-east-1", awslogs-stream-prefix = "app" }
    }
  }])
}

resource "aws_lb" "app" {
  name               = "property-alb"
  load_balancer_type = "application"
  subnets            = module.vpc.public_subnets
  security_groups    = [aws_security_group.alb.id]
}

resource "aws_lb_target_group" "app" {
  name        = "property-tg"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = module.vpc.vpc_id
  health_check {
    path     = "/health"
    interval = 10
  }
  deregistration_delay = 10
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_ecs_service" "app" {
  name            = "property-api-service"
  cluster         = aws_ecs_cluster.training.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 2 # one task per AZ
  launch_type     = "FARGATE"
  network_configuration {
    subnets         = module.vpc.private_subnets
    security_groups = [aws_security_group.task.id]
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = local.name
    container_port   = 8080
  }
  depends_on = [aws_lb_listener.http]
}

# ---------- Observability (Week 11) ----------
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "training-dashboard"
  dashboard_body = jsonencode({
    widgets = [{
      type = "metric", x = 0, y = 0, width = 12, height = 6
      properties = {
        metrics = [["AWS/ECS", "CPUUtilization", "ServiceName", aws_ecs_service.app.name, "ClusterName", aws_ecs_cluster.training.name]]
        period  = 60, stat = "Average", region = "us-east-1", title = "ECS CPU Utilization"
      }
    }]
  })
}

resource "aws_sns_topic" "alerts" {
  name = "training-alerts"
}

resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "high-cpu-property-api"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  dimensions          = { ServiceName = aws_ecs_service.app.name, ClusterName = aws_ecs_cluster.training.name }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 2
  threshold           = 70
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

output "alb_url" {
  value = "http://${aws_lb.app.dns_name}"
}
