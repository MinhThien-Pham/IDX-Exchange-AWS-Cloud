# Week 12 — Capstone: PropertyLite in Production

Everything is in `main.tf`. Nothing was clicked by hand.

## Architecture

```mermaid
flowchart LR
  user((User)) --> alb[ALB :80<br/>public subnets]
  alb --> t1[ECS Fargate task<br/>private subnet us-east-1a]
  alb --> t2[ECS Fargate task<br/>private subnet us-east-1b]
  t1 & t2 --> ddb[(DynamoDB<br/>Properties)]
  t1 & t2 -. NAT Gateway .-> ecr[ECR property-api]
  sm[Secrets Manager<br/>propertylite/config] -. injected at start .-> t1 & t2
  gh[GitHub Actions<br/>OIDC] -->|build + push + deploy| ecr
  cw[CloudWatch dashboard<br/>+ high-cpu alarm] --> sns[SNS training-alerts]
```

| Part | From week | Now |
|---|---|---|
| Network | 5 | VPC with 2 public + 2 private subnets, 1 NAT Gateway |
| Compute | 6 + 9 | ECS Fargate (2 tasks, 1 per AZ) behind an ALB, instead of EC2/ASG |
| Data | 4 + 7 | `load_properties()` now scans the DynamoDB `Properties` table instead of the CSV |
| Delivery | 10 | A push to `main` (changes in `propertylite/`) builds, pushes to ECR, and redeploys |
| Observability | 11 | `training-dashboard` + `high-cpu-property-api` alarm → SNS |

## Setup / teardown

```
cd week-12
terraform init
terraform apply      # creates everything (ECR starts empty)
# first image: push a change to propertylite/ on main, or build + push once by hand
terraform destroy    # removes everything, ECR repo included
```

Check: `curl <alb_url>/health` returns `{"status":"ok","version":"1.2"}`, and `curl <alb_url>/properties/R100234` returns the row from DynamoDB.

![Dashboard](dashboard.png)
![Alarm](alarm.png)

## Depth item 1: Secrets management

The app's config (`PROPERTIES_TABLE`) lives in Secrets Manager (`propertylite/config`), not in the image or as plain text in the task definition. The task definition uses `secrets` → `valueFrom`, so ECS reads the value when the task starts. Only the execution role can read that secret, and only the task role can read the table (`Scan`, `GetItem`).

## Depth item 2: Disaster-recovery runbook

**Drill:** I stopped the only task in us-east-1a to act like that AZ failed, while I kept calling `/properties` through the ALB.

| Measured | Result |
|---|---|
| Failed requests during the drill | **0** of 50 (the us-east-1b task kept serving) |
| RTO (time until 2 healthy targets again) | **~74 seconds** |
| RPO | **0**. The tasks are stateless, and DynamoDB already copies data across AZs |

**Runbook if one AZ goes down:**
1. Check the ALB target group: the bad AZ's target shows unhealthy or draining.
2. Do nothing at first. The ALB stops sending traffic there, and ECS starts a new task to get back to 2.
3. If ECS can't place a task in that AZ, it uses the other AZ. Check with `aws ecs describe-tasks ... --query "tasks[].availabilityZone"`.
4. If the NAT Gateway's AZ (us-east-1a) is the one that failed, new tasks can't pull images. Fix: set `single_nat_gateway = false` and `terraform apply` (one NAT per AZ).

## Recorded walkthrough

▶️ **[Demo video on YouTube](https://youtu.be/YY-RaZtB5E4)** (~7 min): architecture, `terraform apply` from scratch, a real deploy through GitHub Actions, Secrets Manager, the AZ-failure drill, monitoring, and `terraform destroy`.

## Practice exams

See [practice-exams.md](practice-exams.md).
