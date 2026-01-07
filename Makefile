# =========================================
# Project Makefile
# =========================================

CLUSTER_NAME := jr-portfolio

REQUIRED_BINS := docker kubectl helm terraform

KUBECTL := kubectl
HELM := helm

.PHONY: up down status check-deps producer

# =========================================
# Check required dependencies
# =========================================
check-deps:
	@echo "🔍 Checking required dependencies..."
	@MISSING=0; \
	for bin in $(REQUIRED_BINS); do \
		if ! command -v $$bin >/dev/null 2>&1; then \
			echo "❌ Missing dependency: $$bin"; \
			MISSING=1; \
		fi; \
	done; \
	if [ "$$MISSING" = "1" ]; then \
		echo ""; \
		echo "👉 Please install the missing dependencies:"; \
		echo "   Docker  : https://docs.docker.com/get-docker/"; \
		echo "   kubectl : https://kubernetes.io/docs/tasks/tools/"; \
		echo "   Helm    : https://helm.sh/docs/intro/install/"; \
		echo "   Terraform : https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli"; \
		echo ""; \
		exit 1; \
	fi
	@echo "✅ All dependencies are installed"

# =========================================
# Create and deploy local environment
# =========================================
up: check-deps
	@echo "🚀 Starting local Kubernetes environment..."

	# Check if the kind cluster already exists
	@if $(KIND) get clusters | grep -q "^$(CLUSTER_NAME)$$"; then \
		echo "❌ Kind cluster '$(CLUSTER_NAME)' already exists!"; \
		echo "👉 To remove it, run: make down"; \
		exit 1; \
	fi

	# Check if the kubectl context already exists
	@if $(KUBECTL) config get-contexts -o name | grep -q "^kind-$(CLUSTER_NAME)$$"; then \
		echo "❌ Context 'kind-$(CLUSTER_NAME)' already exists!"; \
		echo "👉 To remove the old cluster and context, run: make down"; \
		exit 1; \
	fi

	# Create the kind cluster
	@echo "🔧 Creating kind cluster '$(CLUSTER_NAME)'..."
	@$(KIND) create cluster --name $(CLUSTER_NAME) --config $(KIND_CONFIG)

	# Explicit context for all commands
	@KUBECTL_CONTEXT="kind-$(CLUSTER_NAME)"; \
	echo "📡 Using kubectl context: $$KUBECTL_CONTEXT"

	# Install KEDA via Helm
	@echo "⚙️ Installing KEDA via Helm..."
	@$(HELM) repo add kedacore https://kedacore.github.io/charts >/dev/null 2>&1 || true
	@$(HELM) repo update
	@$(HELM) upgrade --install keda kedacore/keda --namespace keda --create-namespace --kube-context kind-$(CLUSTER_NAME)

	# --------------------------
	# Install Strimzi Kafka Operator
	# --------------------------
	@echo "☕ Installing Strimzi Kafka Operator..."
	@$(HELM) repo add strimzi https://strimzi.io/charts/
	@$(HELM) repo update
	@$(HELM) upgrade --install strimzi strimzi/strimzi-kafka-operator \
		--namespace kafka --create-namespace \
		--kube-context kind-$(CLUSTER_NAME)

	# Apply Kafka cluster CR (from yaml)
	@echo "📦 Deploying Kafka cluster via Strimzi..."
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) apply -f k8s/kafka-node-pool.yaml
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) apply -f k8s/kafka-cluster.yaml
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) apply -f k8s/kafka-topic.yaml
	echo "⏱️ Waiting for Kafka cluster to be ready..."
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) wait kafka/jr-cluster -n kafka --for=condition=Ready --timeout=300s

	# Deploy consumer + KEDA ScaledObject
	@echo "⚡ Deploying consumer + KEDA..."
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) apply -f k8s/consumer-deployment.yaml
	@$(KUBECTL) --context kind-$(CLUSTER_NAME) apply -f k8s/consumer-scaledobject.yaml

	@echo ""
	@echo "✅ Environment is ready!"
	@echo "➡️ Check pods: kubectl --context kind-$(CLUSTER_NAME) get pods"

# =========================================
# Delete cluster
# =========================================
down:
	@echo "🧹 Cleaning up environment..."
	@if $(KIND) get clusters | grep -q "^$(CLUSTER_NAME)$$"; then \
		$(KIND) delete cluster --name $(CLUSTER_NAME); \
		echo "✅ Kind cluster '$(CLUSTER_NAME)' deleted"; \
	else \
		echo "ℹ️ Kind cluster '$(CLUSTER_NAME)' does not exist"; \
	fi

# ========================================
# Producer Environment Setup
# ========================================
produce:
	@echo "🚀 Starting Kafka producer job..."
	kubectl delete job kafka-producer -n kafka --ignore-not-found
	kubectl apply -f k8s/producer-job.yaml

