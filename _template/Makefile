SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c
.DEFAULT_GOAL := help

LAB    := labNN-short-topic
REGION ?= us-east-1
TF     := terraform -chdir=terraform
export AWS_REGION := $(REGION)
export TF_VAR_region := $(REGION)
export TF_VAR_lab := $(LAB)

.PHONY: help check up test down verify-clean diagram slides

help: ## List targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "%-14s %s\n", $$1, $$2}'

check: ## Format and validate Terraform without AWS access
	$(TF) fmt -check -recursive
	$(TF) init -backend=false -input=false >/dev/null
	$(TF) validate

up: ## Build everything
	$(TF) init -input=false
	$(TF) apply -auto-approve -input=false

test: ## Run the experiment and write sanitized results
	./experiment/run.sh

down: ## Destroy everything, then confirm nothing is left
	$(TF) destroy -auto-approve -input=false
	$(MAKE) verify-clean

verify-clean: ## Fail if any resource of this lab still exists
	./scripts/verify-clean.sh $(LAB)

diagram: ## Render the architecture diagram
	cd diagram && uv run --script architecture.py

slides: ## Build the slide PDF
	marp --allow-local-files --pdf slides/slides.md -o slides/slides.pdf
