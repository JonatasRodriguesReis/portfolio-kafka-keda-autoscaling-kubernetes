# =========================================
# Project Makefile
# Supports:
#  - Local KIND cluster
#  - AWS EKS cluster via Terraform
# =========================================

# -----------------------------------------
# Global configuration
# -----------------------------------------
CLUSTER_NAME := jr-portfolio
KIND_CONFIG  := environments/kind/kind-config.yaml

ENV ?= kind   # kind | eks

KUBECTL := kubectl
HELM := helm
KIND := kind
TERRAFORM := terraform

KIND_CONTEXT := kind-$(CLUSTER_NAME)
EKS_CONTEXT  := arn:aws:eks   # prefix only, resolved dynamically

REQUIRED_KIND_BINS := docker kubectl helm kind
REQUIRED_EKS_BINS  := docker kubectl helm terraform aws

MAKE := make

.PHONY: up down status \
        kind-up kind-down \
        eks-up eks-down \
        deploy-k8s render-kafka \
        check-kind-deps check-eks-deps \
        producer

# =========================================
# Entry point
# =========================================
up:
	@echo "🚀 Deploying environment: $(ENV)"
ifeq ($(ENV),kind)
	$(MAKE) kind-up
else ifeq ($(ENV),eks)
	$(MAKE) eks-up
else
	@echo "❌ Invalid ENV=$(ENV). Use ENV=kind or ENV=eks"
	@exit 1
endif

# =========================================
# Dependency checks
# =========================================
check-kind-deps:
	@echo "🔍 Checking KIND dependencies..."
	@MISSING=0; \
	for bin in $(REQUIRED_KIND_BINS); do \
		if ! command -v $$bin >/dev/null 2>&1; then \
			echo "❌ Missing dependency: $$bin"; \
			MISSING=1; \
		fi; \
	done; \
	if [ "$$MISSING" = "1" ]; then exit 1; fi
	@echo "✅ All KIND dependencies are installed"

check-eks-deps:
	@echo "🔍 Checking EKS dependencies..."
	@MISSING=0; \
	for bin in $(REQUIRED_EKS_BINS); do \
		if ! command -v $$bin >/dev/null 2>&1; then \
			echo "❌ Missing dependency: $$bin"; \
			MISSING=1; \
		fi; \
	done; \
	if [ "$$MISSING" = "1" ]; then exit 1; fi
	@echo "✅ All EKS dependencies are installed"

# =========================================
# KIND flow
# =========================================
kind-up: check-kind-deps
	@echo "🚀 Starting KIND environment..."

	@if $(KIND) get clusters | grep -q "^$(CLUSTER_NAME)$$"; then \
		echo "❌ KIND cluster '$(CLUSTER_NAME)' already exists."; \
		echo "👉 Run 'make kind-down' first."; \
		exit 1; \
	fi

	@$(KIND) create cluster --name $(CLUSTER_NAME) --config $(KIND_CONFIG)

	@$(KUBECTL) config use-context $(KIND_CONTEXT)

	@$(MAKE) deploy-k8s ENV=kind CONTEXT=$(KIND_CONTEXT)

kind-down:
	@echo "🧹 Deleting KIND cluster..."
	@$(KIND) delete cluster --name $(CLUSTER_NAME) || true

# =========================================
# EKS flow (Terraform)
# =========================================
eks-up: check-eks-deps
	@echo "🚀 Creating EKS cluster via Terraform..."

	cd environments/eks/terraform && \
	$(TERRAFORM) init && \
	$(TERRAFORM) apply -auto-approve

	@echo "📡 Updating kubeconfig..."
	aws eks update-kubeconfig \
		--name $(CLUSTER_NAME)-cluster \
		--region us-west-2

	@$(MAKE) deploy-k8s ENV=eks CONTEXT=$$($(KUBECTL) config current-context)

eks-down:
	@echo "🧹 Destroying EKS cluster..."
	cd environments/eks/terraform && $(TERRAFORM) destroy -auto-approve

# =========================================
# Kubernetes stack (shared)
# =========================================
deploy-k8s:
	@echo "⚙️ Deploying Kubernetes stack (ENV=$(ENV))"

	@echo "➡️ Installing KEDA..."
	@$(HELM) repo add kedacore https://kedacore.github.io/charts >/dev/null 2>&1 || true
	@$(HELM) repo update
	@$(HELM) upgrade --install keda kedacore/keda \
		--namespace keda --create-namespace \
		--kube-context $(CONTEXT)

	@echo "☕ Installing Strimzi..."
	@$(HELM) repo add strimzi https://strimzi.io/charts/ >/dev/null 2>&1 || true
	@$(HELM) repo update
	@$(HELM) upgrade --install strimzi strimzi/strimzi-kafka-operator \
		--namespace kafka --create-namespace \
		--kube-context $(CONTEXT)

	@$(MAKE) render-kafka ENV=$(ENV) CONTEXT=$(CONTEXT)

	@echo "⚡ Deploying consumer + KEDA ScaledObject..."
	@$(KUBECTL) --context $(CONTEXT) apply -f k8s/consumer/consumer-deployment.yaml
	@$(KUBECTL) --context $(CONTEXT) apply -f k8s/keda/scaledobject.yaml

	@echo "✅ Environment ready!"

# =========================================
# Kafka render by environment
# =========================================
render-kafka:
	@echo "☕ Deploying Kafka cluster (ENV=$(ENV))"

	@$(KUBECTL) --context $(CONTEXT) apply -f k8s/kafka/base/kafka-cluster.yaml
	@$(KUBECTL) --context $(CONTEXT) apply -f k8s/kafka/base/kafka-topic.yaml

ifeq ($(ENV),kind)
	@echo "🟢 Using ephemeral storage (KIND)"
	$(KUBECTL) --context $(CONTEXT) apply -f k8s/kafka/kind/kafka-node-pool.yaml
endif

ifeq ($(ENV),eks)
	@echo "🟠 Using EBS storage (EKS)"
	$(KUBECTL) --context $(CONTEXT) apply -f k8s/kafka/eks/kafka-node-pool.yaml
endif

	@echo "⏱️ Waiting for Kafka to be Ready..."
	@$(KUBECTL) --context $(CONTEXT) wait kafka/jr-cluster \
		-n kafka --for=condition=Ready --timeout=600s

# =========================================
# Producer
# =========================================
producer:
	@echo "🚀 Deploying Kafka producer job..."
	@$(KUBECTL) delete job kafka-producer -n kafka --ignore-not-found
	@$(KUBECTL) apply -f k8s/producer/producer-job.yaml
