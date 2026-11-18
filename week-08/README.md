# Week 8 — Infrastructure as Code

`main.tf` rebuilds my Week 5 VPC (`training-vpc-tf`, 10.1.0.0/16, 2 AZs, 1 NAT) with the Terraform VPC module.

![VPC in console](vpc-console.png)

- **plan** — shows what Terraform will create, change or destroy. Nothing happens yet, I read it first.
- **apply** — actually makes those changes in AWS (19 resources for me).
- **destroy** — deletes everything Terraform made.

**Why state matters:** `terraform.tfstate` is how Terraform remembers which real resources it owns. If I change something in the console, the state is wrong (drift) and plan can try to recreate it. So after Terraform owns a resource, I only change it through Terraform. State can hold secrets, so it's in `.gitignore`.
