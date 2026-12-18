# Week 11 — Well-Architected Review of PropertyLite

Scores are 1–5 for my capstone in progress (ECS Fargate + ALB + DynamoDB, deployed by GitHub Actions).

| Pillar | Score | Gap | Fix |
|---|---|---|---|
| Operational Excellence | 3 | Only one dashboard widget (CPU) and no runbook yet | Add memory + ALB 5xx widgets and write a short runbook (Week 12) |
| Security | 3 | Config was in plain env vars, and the CI role has broad `FullAccess` policies | Move config to Secrets Manager; narrow the CI role to one cluster + one ECR repo |
| Reliability | 2 | Only 1 task in 1 AZ, no load balancer | Run 2 tasks across 2 AZs behind an ALB |
| Performance Efficiency | 3 | App reads a CSV file on every request | Read from DynamoDB instead (Week 12 code change) |
| Cost Optimization | 4 | NAT Gateway costs money even when idle | Use one NAT only, and destroy everything after each lab |
| Sustainability | 4 | Tasks run all day even with no traffic | Keep tasks small (0.25 vCPU) and scale to 0 outside demos |

## Lab notes

- `dashboard.json` is the dashboard body for `aws cloudwatch put-dashboard`. The alarm is `high-cpu-property-api` (CPU > 70% for 2 minutes → SNS `training-alerts`, email subscription confirmed). In Week 12 both are created by Terraform.
- **Alarm test:** I load tested `/properties` through the ALB with 128 threads on 1 task. CPU **Maximum** hit 100% every minute, but the 1-minute **Average** stayed at 50–70% (once 71.8%), so the alarm never saw 2 datapoints above 70 in a row. The Flask dev server stalls when it's overloaded, so average CPU never stays high. To check the alarm → SNS → email path, I used `aws cloudwatch set-alarm-state --state-value ALARM`. The email *ALARM: "high-cpu-property-api" in US East (N. Virginia)* arrived within a minute.
- **Cost Explorer (last 7 days, by service):** every service showed $0.00, because I tear down after each lab. My main cost drivers across the program were the NAT Gateway (hourly charge), ALB (hourly charge), and EC2/Fargate compute.
- **Trusted Advisor:** on the Basic plan, "Low Utilization Amazon EC2 Instances" is locked. It needs Business support.
