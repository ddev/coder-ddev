# Makefile for building and pushing coder-ddev Docker image and templates

# Configuration
IMAGE_NAME := ddev/coder-ddev
VERSION := $(shell cat VERSION 2>/dev/null || echo "1.0.0-beta1")
DOCKERFILE_DIR := image
DOCKERFILE := $(DOCKERFILE_DIR)/Dockerfile

# Template directories (name == directory name == Coder template name).
# ci-lock is a separate CI-only mutex template (see ci-lock/template.tf) --
# deliberately excluded here since it has no shared assets to vendor and no
# image_version variable; it gets its own validate/push handling below.
TEMPLATES := drupal-core drupal-contrib freeform

# Host path to the drupal-core seed cache (bind-mounted read-only into workspaces).
# This path is specific to the server where the template is deployed.
# Override with: make push-template-drupal-core DRUPAL_CACHE_PATH=/other/path/drupal-core-seed
DRUPAL_CACHE_PATH ?= $(HOME)/cache/drupal-core-seed ##v Host path to drupal-core seed cache; override per-server

# Whether to activate the pushed template version immediately.
# Set to false to push for testing before promoting:
#   make push-template-drupal-core ACTIVATE=false
#   coder templates versions list drupal-core          # grab the new version name
#   coder create --template drupal-core --template-version <version> test-ws --yes
#   coder templates versions promote drupal-core <version>
ACTIVATE ?= true ##v Set to false to push a template version without activating it (test before promoting)

# Full image tag
IMAGE_TAG := $(IMAGE_NAME):$(VERSION)
IMAGE_LATEST := $(IMAGE_NAME):latest

# Per-template extra variables passed to `coder templates push`
TEMPLATE_VARS_drupal-core      := --variable workspace_image_registry=index.docker.io/$(IMAGE_NAME) \
                                   --variable cache_path=$(DRUPAL_CACHE_PATH)
TEMPLATE_VARS_drupal-contrib   := --variable workspace_image_registry=index.docker.io/$(IMAGE_NAME)
TEMPLATE_VARS_freeform         := --variable workspace_image_registry=index.docker.io/$(IMAGE_NAME)

# Per-template display metadata set via `coder templates edit` after push
# (coder templates push only supports --name, not --description)
TEMPLATE_EDIT_drupal-core      := --display-name "Drupal Core Development" \
                                   --description "Drupal core dev environment: full DDEV stack, core clone, Umami demo site. Built on the amateescu/ddev-drupal-dev add-on."
TEMPLATE_EDIT_drupal-contrib   := --display-name "Drupal Contrib Development" \
                                   --description "Drupal contrib module/theme dev: clone any drupal.org project, optional issue branch. Uses ddev/ddev-drupal-contrib."
TEMPLATE_EDIT_freeform         := --display-name "DDEV Freeform" \
                                   --description "Multi-project DDEV workspace: each project gets its own URL via ddev-router Host-header routing." \
                                   --default-ttl 24h

# Shared recipe for pushing any template (call with template name as argument)
define push_template
	@echo "Pushing Coder template $(1) (image_version=$(VERSION))..."
	coder templates push --directory $(1) $(1) --yes --activate=$(ACTIVATE) --variable image_version=$(VERSION) $(TEMPLATE_VARS_$(1))
	@echo "Setting template metadata for $(1)..."
	coder templates edit $(1) --yes $(TEMPLATE_EDIT_$(1))
	@echo "Template $(1) push complete"
endef

# Default target
.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help message
	@echo "Usage: make [target] [VAR=value ...]"
	@echo ""
	@echo "Targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-42s %s\n", $$1, $$2}'
	@echo ""
	@echo "Variables (override on command line, e.g. make push-template-drupal-core ACTIVATE=false):"
	@grep -E '^[A-Z_]+ \?=.*##v .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = " \\?=.*##v "}; {printf "  %-42s %s\n", $$1, $$2}'

.PHONY: build
build: ## Build Docker image with cache
	@echo "Building $(IMAGE_TAG)..."
	docker build -t $(IMAGE_TAG) -t $(IMAGE_LATEST) $(DOCKERFILE_DIR)
	@echo "Build complete: $(IMAGE_TAG)"

.PHONY: build-no-cache
build-no-cache: ## Build Docker image without cache
	@echo "Building $(IMAGE_TAG) without cache..."
	docker build --no-cache -t $(IMAGE_TAG) -t $(IMAGE_LATEST) $(DOCKERFILE_DIR)
	@echo "Build complete: $(IMAGE_TAG)"

.PHONY: push
push: ## Push Docker image to registry
	@echo "Pushing $(IMAGE_TAG)..."
	docker push $(IMAGE_TAG)
	@echo "Pushing $(IMAGE_LATEST)..."
	docker push $(IMAGE_LATEST)
	@echo "Push complete"

.PHONY: build-and-push
build-and-push: build push ## Build and push Docker image with cache

.PHONY: build-and-push-no-cache
build-and-push-no-cache: build-no-cache push ## Build and push Docker image without cache

.PHONY: login
login: ## Login to Docker registry
	@echo "Logging in to Docker Hub..."
	docker login

.PHONY: test
test: ## Test the built image by running it
	@echo "Testing $(IMAGE_TAG)..."
	docker run --rm $(IMAGE_TAG) ddev --version
	docker run --rm $(IMAGE_TAG) docker --version
	docker run --rm $(IMAGE_TAG) node --version
	@echo "Test complete"

.PHONY: sync-claude-module
sync-claude-module: ## Vendor modules/claude-remote-control into each template dir (coder templates push only bundles the single --directory given to it, so a shared "../modules" reference doesn't survive the push; each template needs its own copy)
	@for t in $(TEMPLATES); do \
		rm -rf $$t/modules/claude-remote-control; \
		mkdir -p $$t/modules; \
		cp -r modules/claude-remote-control $$t/modules/claude-remote-control; \
	done
	@echo "Synced modules/claude-remote-control into: $(TEMPLATES)"

.PHONY: sync-claude-runner-module
sync-claude-runner-module: ## Vendor modules/claude-self-hosted-runner into freeform, the only template that offers it (same reason as sync-claude-module: push only bundles the given --directory)
	@rm -rf freeform/modules/claude-self-hosted-runner
	@mkdir -p freeform/modules
	@cp -r modules/claude-self-hosted-runner freeform/modules/claude-self-hosted-runner
	@echo "Synced modules/claude-self-hosted-runner into: freeform"

.PHONY: sync-vscode-extensions
sync-vscode-extensions: ## Vendor shared/vscode-extensions.tf into each template dir (same reason as sync-claude-module: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/vscode-extensions.tf $$t/vscode-extensions.tf; \
	done
	@echo "Synced shared/vscode-extensions.tf into: $(TEMPLATES)"

.PHONY: sync-docker-daemon-module
sync-docker-daemon-module: ## Vendor modules/docker-daemon into each template dir (same reason as sync-claude-module: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		rm -rf $$t/modules/docker-daemon; \
		mkdir -p $$t/modules; \
		cp -r modules/docker-daemon $$t/modules/docker-daemon; \
	done
	@echo "Synced modules/docker-daemon into: $(TEMPLATES)"

.PHONY: sync-bashrc-guard
sync-bashrc-guard: ## Vendor shared/bashrc-symlink-guard.sh into each template dir (same reason as sync-vscode-extensions: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/bashrc-symlink-guard.sh $$t/bashrc-symlink-guard.sh; \
	done
	@echo "Synced shared/bashrc-symlink-guard.sh into: $(TEMPLATES)"

.PHONY: sync-ssh-agent-setup
sync-ssh-agent-setup: ## Vendor shared/ssh-agent-setup.sh into each template dir (same reason as sync-vscode-extensions: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/ssh-agent-setup.sh $$t/ssh-agent-setup.sh; \
	done
	@echo "Synced shared/ssh-agent-setup.sh into: $(TEMPLATES)"

.PHONY: sync-mkcert-setup
sync-mkcert-setup: ## Vendor shared/mkcert-setup.sh into each template dir (same reason as sync-vscode-extensions: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/mkcert-setup.sh $$t/mkcert-setup.sh; \
	done
	@echo "Synced shared/mkcert-setup.sh into: $(TEMPLATES)"

.PHONY: sync-gopls-mcp-setup
sync-gopls-mcp-setup: ## Vendor shared/gopls-mcp-setup.sh into each template dir (same reason as sync-vscode-extensions: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/gopls-mcp-setup.sh $$t/gopls-mcp-setup.sh; \
	done
	@echo "Synced shared/gopls-mcp-setup.sh into: $(TEMPLATES)"

.PHONY: sync-dotfiles
sync-dotfiles: ## Vendor shared/dotfiles.tf, shared/dotfiles-merge.sh and shared/dotfiles-save.sh into each template dir (same reason as sync-vscode-extensions: push only bundles the given --directory)
	@for t in $(TEMPLATES); do \
		cp shared/dotfiles.tf shared/dotfiles-merge.sh shared/dotfiles-save.sh $$t/; \
	done
	@echo "Synced shared/dotfiles.tf, shared/dotfiles-merge.sh and shared/dotfiles-save.sh into: $(TEMPLATES)"

.PHONY: sync-shared
sync-shared: sync-claude-module sync-claude-runner-module sync-vscode-extensions sync-docker-daemon-module sync-bashrc-guard sync-ssh-agent-setup sync-mkcert-setup sync-gopls-mcp-setup sync-dotfiles ## Vendor all shared Terraform assets (modules + vscode-extensions.tf) into each template dir

.PHONY: validate
validate: sync-shared ## Validate all Terraform templates (requires terraform in PATH)
	@for t in $(TEMPLATES); do \
		echo "--- Validating $$t ---"; \
		(cd $$t && terraform init -backend=false -input=false -no-color && terraform validate -no-color) || exit 1; \
	done
	@echo "--- Validating ci-lock ---"
	@(cd ci-lock && terraform init -backend=false -input=false -no-color && terraform validate -no-color) || exit 1
	@echo "All templates valid."

.PHONY: fmt-check
fmt-check: ## Check Terraform formatting across all templates
	terraform fmt -check -recursive

.PHONY: test-templates
test-templates: sync-shared ## Run Terraform mock unit tests for all templates (requires terraform in PATH)
	@for t in $(TEMPLATES); do \
		echo "--- Testing $$t ---"; \
		(cd $$t && terraform test) || exit 1; \
	done
	@python3 scripts/test_codex_remote.py
	@echo "All template tests passed."

# --- Documentation (Zensical, same setup as ddev/ddev; published by Read the Docs) ---
# Install the docs toolchain with: pip install -r docs/requirements.txt
# and markdownlint with: npm install -g markdownlint-cli

.PHONY: zensical
zensical: ## Build the docs site in docs/content with Zensical (strict, like Read the Docs)
	zensical build --clean --strict

.PHONY: zensical-serve
zensical-serve: ## Preview the docs site locally at http://localhost:8000 with live reload
	zensical serve

.PHONY: markdownlint
markdownlint: ## Lint the docs Markdown with markdownlint (config in .markdownlint.jsonc)
	markdownlint --config .markdownlint.jsonc docs/content

.PHONY: check-doc-params
check-doc-params: ## Check that deep-link param.<name> values in the docs exist as coder_parameters
	scripts/check-doc-params.sh

.PHONY: docs-check
docs-check: zensical markdownlint check-doc-params ## Run all local docs checks

.PHONY: push-staging
push-staging: ## Push all templates to staging-coder.ddev.com inactive (ACTIVATE=false); requires CODER_URL set to staging
	$(MAKE) push-all-templates ACTIVATE=false

.PHONY: archive-inactive-versions
archive-inactive-versions: ## Archive all inactive template versions (requires coder CLI pointed at target instance)
	@for t in $(TEMPLATES); do \
		echo "--- Archiving inactive versions for $$t ---"; \
		versions=$$(coder templates versions list $$t --output json 2>/dev/null | jq -r '.[] | select(.active == false) | .TemplateVersion.name'); \
		if [ -z "$$versions" ]; then \
			echo "  No inactive versions."; \
		else \
			for v in $$versions; do \
				coder templates versions archive $$t --yes $$v 2>/dev/null \
					&& echo "  Archived $$v" \
					|| echo "  Skipped $$v (in use by a workspace)"; \
			done; \
		fi; \
	done

.PHONY: clean
clean: ## Remove local image
	@echo "Removing local images..."
	docker rmi $(IMAGE_TAG) $(IMAGE_LATEST) 2>/dev/null || true
	@echo "Clean complete"

.PHONY: info
info: ## Show image and template information
	@echo "Version:        $(VERSION)"
	@echo "Image Name:     $(IMAGE_NAME)"
	@echo "Image Tag:      $(IMAGE_TAG)"
	@echo "Latest Tag:     $(IMAGE_LATEST)"
	@echo "Dockerfile:     $(DOCKERFILE)"
	@echo "Templates:      $(TEMPLATES)"

# --- Template push targets ---

.PHONY: push-template-drupal-core
push-template-drupal-core: sync-shared ## Push drupal-core template to Coder
	$(call push_template,drupal-core)

.PHONY: push-template-drupal-contrib
push-template-drupal-contrib: sync-shared ## Push drupal-contrib template to Coder
	$(call push_template,drupal-contrib)

.PHONY: push-template-freeform
push-template-freeform: sync-shared ## Push freeform template to Coder
	$(call push_template,freeform)

.PHONY: push-template-ci-lock
push-template-ci-lock: ## Push the ci-lock CI-mutex template to Coder (no image, no shared assets -- see ci-lock/template.tf)
	@echo "Pushing Coder template ci-lock..."
	coder templates push --directory ci-lock ci-lock --yes --activate=$(ACTIVATE)
	@echo "Setting template metadata for ci-lock..."
	coder templates edit ci-lock --yes --display-name "CI Lock (internal)" --description "CI-internal mutex for the staging box. Not a development environment -- do not use."
	@echo "Template ci-lock push complete"

.PHONY: push-all-templates
push-all-templates: push-template-drupal-core push-template-drupal-contrib push-template-freeform push-template-ci-lock ## Push all templates to Coder (no image build)
	@echo "All templates pushed!"

# --- Deploy targets ---

.PHONY: deploy-drupal-core
deploy-drupal-core: push-template-drupal-core ## Deploy drupal-core template (uses existing image)
	@echo "Deployment of drupal-core complete!"

.PHONY: deploy-drupal-contrib
deploy-drupal-contrib: push-template-drupal-contrib ## Deploy drupal-contrib template (uses existing image)
	@echo "Deployment of drupal-contrib complete!"

.PHONY: deploy-freeform
deploy-freeform: push-template-freeform ## Deploy freeform template (uses existing image)
	@echo "Deployment of freeform complete!"

.PHONY: deploy-all
deploy-all: build-and-push push-all-templates ## Build image, push image, and push all templates
	@echo "All templates deployed!"
