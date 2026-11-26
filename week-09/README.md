# Week 9 — Containers & Orchestration

I put PropertyLite in a Docker image, pushed it to ECR (`property-api`), and ran it on ECS Fargate with Terraform (`main.tf`).

- `Dockerfile` — same app.py, now in a container
- `task-definition.json` — the task definition from `aws ecs describe-task-definition`
- `main.tf` — VPC + security group (port 8080) + cluster + IAM role + task definition + service

The task runs in a public subnet with a public IP, so I don't need a NAT Gateway.

![Running task](ecs-running-task.png)
![curl health](curl-health.png)
