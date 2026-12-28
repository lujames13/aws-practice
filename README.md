# aws-practice

A catalogue of small, standalone AWS architecture labs. Each one takes an idea,
often from AWS Solutions Architect Professional practice questions, and turns it into:

1. A one-command Terraform build and teardown
2. An architecture diagram and a written trade-off analysis
3. A reproducible experiment with measured results
4. A slide deck presenting the design to a technical customer

## Labs

| # | Lab | Claim under test | Status |
|---|-----|------------------|--------|
| 01 | [Synchronous vs. queued ingestion](01-sync-vs-queued-ingestion/) | A queue keeps the API fast and loses nothing during overload, but results arrive later | Tested, slides pending |

## Getting started

Requires Linux x86_64 with `curl`, `unzip`, `make`, Node.js, conda and
[uv](https://docs.astral.sh/uv/). Then:

```bash
./scripts/install-tools.sh
git config core.hooksPath .githooks
aws login
```

Inside a lab, run `make help`. The usual sequence is `make up`, `make test`, `make down`.

> **These labs create billable resources.** Read the cost section of a lab first,
> and run `make down` when you finish.

## Conventions

- Labs are standalone: no lab references another, and duplicated code is fine.
- Labs are scaled down. Each README lists the differences from production.
- Terraform state stays local and is never committed.
