# Week 10 — CI/CD with GitHub Actions + OIDC

On every push to `main` that changes `propertylite/`, the workflow builds the image, pushes it to ECR, and tells ECS to deploy it. (The live copy is in `.github/workflows/deploy.yml` at the repo root, because GitHub only runs workflows from there.)

To prove it ships new code, I changed `/health` to return `version: "1.1"`.

![Actions run](actions-run.png)
![curl after deploy](curl-version.png)

## Why OIDC is safer than access keys in GitHub secrets

- **No long-lived keys.** With secrets, an access key sits in GitHub forever. If it leaks, someone can use it until I notice and delete it. With OIDC, GitHub gets a short-lived token for each run, and it expires in about an hour.
- **Nothing to rotate.** There is no secret to copy, store, or rotate.
- **Scoped trust.** The role's trust policy only accepts tokens from my repo (`repo:MinhThien-Pham@102099064/IDX-Exchange-AWS-Cloud@1381674123:*`), so other repos can't assume it.

## Debug note

My first run failed with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. GitHub now puts the owner and repo IDs in the `sub` claim (`repo:MinhThien-Pham@102099064/IDX-Exchange-AWS-Cloud@1381674123:...`), so my trust policy with only the plain repo name never matched. I updated the condition and re-ran the job, and it passed.
