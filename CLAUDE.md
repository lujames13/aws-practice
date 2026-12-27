# aws-practice

Public repo of standalone AWS labs. Reply and write in English.

## Workflow for a new lab

1. **Checkpoint 1:** grill the user on the idea until the design is agreed.
2. Create a branch, copy `_template/` to `NN-short-topic/`, then build without further check-ins:
   design, Terraform, diagram, experiment, README.
3. Deploy, run the experiment, save sanitized results, then `make down`. It must report clean.
4. **Checkpoint 2:** the user reviews everything except slides. Commit locally only until approved.
5. After approval, run `scripts/privacy-check.sh --history`, push and open a PR.
6. Write the slides from the measured results. **Checkpoint 3:** the user reviews them.
7. Add the approved slides to the PR. The user merges.

## Rules

- **Privacy:** never commit emails, usernames, account IDs, real ARNs, IP addresses or resource IDs.
  Never bypass the pre-commit hook. Check images and PDFs by eye, since the scan only reads text.
- **AWS access:** the user runs `aws login`. Never ask for or store passwords or access keys.
- **Scope:** only touch resources of the current lab.
- **Cost:** get approval first if a session is estimated above US$5. The account is on the AWS Free
  plan, which excludes some services; joining AWS Organizations would upgrade it to Paid.
- **Region:** the cheapest suitable one, `us-east-1` by default.
- **Standalone:** labs never reference each other or `_template/`. Duplication is fine.
- **Tooling:** Terraform for infrastructure, `uv` for all Python, `diagrams` for diagrams, Marp for slides.
- **Names:** prefix every resource with the lab name so `verify-clean` can find it.

## Experiments

- Test a falsifiable claim with standard metrics, such as p50/p95/p99 latency, error rate,
  throughput, RTO/RPO or cost per million requests.
- Generate load inside AWS, not from a home connection.
- Never invent or adjust a number. Report failed or surprising runs, and name the limit actually reached.
- Check prices against AWS pricing pages and record the date.

## Slides

English, about 10 slides for 15 minutes. A solutions architect presents to a technical customer.
Include speaker notes and likely customer questions. No company branding.
