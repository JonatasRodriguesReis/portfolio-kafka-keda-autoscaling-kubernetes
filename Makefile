# =========================================
# Project Makefile
# =========================================

CLUSTER_NAME := jr-portfolio
KIND_CONFIG := kind/kind-config.yaml

REQUIRED_BINS := docker kubectl helm kind

KUBECTL := kubectl
HELM := helm
KIND := kind

.PHONY: up down status check-deps install-kind uninstall-kind venv deps producer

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
		echo "   kind    : https://kind.sigs.k8s.io/docs/user/quick-start/"; \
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

	# Add Helm repositories
	@echo "📦 Adding Helm repositories..."
	@$(HELM) repo add bitnami https://charts.bitnami.com/bitnami >/dev/null 2>&1 || true
	@$(HELM) repo add neo4j https://helm.neo4j.com/neo4j >/dev/null 2>&1 || true
	@$(HELM) repo update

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

	# Install Neo4j via Helm
	@echo "🧠 Installing Neo4j..."
	@$(HELM) --kube-context kind-$(CLUSTER_NAME) upgrade --install neo4j neo4j/neo4j -f helm/neo4j-values.yaml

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

# =========================================
# Show status
# =========================================
status:
	@echo "📊 Kind clusters:"
	@$(KIND) get clusters || true
	@echo ""
	@echo "📊 Kubectl contexts:"
	@$(KUBECTL) config get-contexts -o name

# ========================================
# Producer Environment Setup
# ========================================
NAMESPACE ?= kafka
KAFKA_CLUSTER_NAME ?= jr-cluster

VENV_DIR ?= producer/.venv
PYTHON ?= python3
PIP := $(VENV_DIR)/bin/pip
PYTHON_VENV := $(VENV_DIR)/bin/python

REQUIREMENTS := producer/requirements.txt
PRODUCER_SCRIPT := producer/producer.py

venv:
	@if [ ! -d "$(VENV_DIR)" ]; then \
		echo "🐍 Creating Python virtual environment..."; \
		$(PYTHON) -m venv $(VENV_DIR); \
	fi

deps: venv
	@echo "📦 Installing producer dependencies..."
	@$(PIP) install --upgrade pip >/dev/null
	@$(PIP) install -r $(REQUIREMENTS)

producer: deps
	@echo "🔍 Resolving Kafka bootstrap endpoint..."

	@NODE_IP=$$($(KUBECTL) get nodes \
		-o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}'); \
	NODE_PORT=$$($(KUBECTL) -n $(NAMESPACE) get svc \
		$(KAFKA_CLUSTER_NAME)-kafka-external-bootstrap \
		-o jsonpath='{.spec.ports[0].nodePort}'); \
	if [ -z "$$NODE_IP" ] || [ -z "$$NODE_PORT" ]; then \
		echo "❌ Failed to resolve NodeIP or NodePort"; \
		exit 1; \
	fi; \
	echo "✅ Kafka bootstrap: $$NODE_IP:$$NODE_PORT"; \
	echo "🚀 Starting producer..."; \
	BOOTSTRAP_SERVERS=$$NODE_IP:$$NODE_PORT \
	$(PYTHON_VENV) $(PRODUCER_SCRIPT)
