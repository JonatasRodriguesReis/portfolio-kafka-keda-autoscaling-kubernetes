# Kafka + KEDA Autoscaling on Kubernetes (Local, Production-Inspired)

## 📌 Summary

This project demonstrates an **event-driven autoscaling architecture** using **Apache Kafka**, **Kubernetes**, and **KEDA**. Kafka lag is used as the scaling signal to automatically adjust the number of consumer pods.

The goal is not only to deploy the stack, but to **understand real-world constraints** such as Kafka partitioning, consumer group behavior, and the limits of autoscaling. The entire setup runs locally using **Kind (Kubernetes in Docker)** and can be started with a single command, making it easy to evaluate and reproduce.

---

## 🎯 Objectives

- Demonstrate Kafka-based autoscaling using KEDA
- Explore Kafka consumer group scalability limits
- Show how HPA reacts to external (event-driven) metrics
- Provide a reproducible, recruiter-friendly local setup
- Document architectural decisions and trade-offs

---

## 🏗️ Architecture Overview

```
Producer (host)
   |
   v
Kafka (Strimzi, Kubernetes)
   |
   v
Kafka Consumers (Deployment)
   |
   v
KEDA → HPA → Pod autoscaling based on lag
```

### Components

| Component         | Purpose                         |
| ----------------- | ------------------------------- |
| Kafka (Strimzi)   | Event streaming platform        |
| Producer (Python) | Generates load                  |
| Consumer (Python) | Processes events                |
| KEDA              | Converts Kafka lag into metrics |
| HPA               | Scales consumer pods            |
| Kind              | Local Kubernetes cluster        |

---

## ⚙️ Kafka Scaling Fundamentals

### Partitions Define Scalability

- Kafka topics are divided into partitions
- **Only one consumer per partition** in a consumer group
- Maximum parallel consumers = number of partitions

Example:

- 6 partitions → at most 6 consumers
- Scaling beyond that has no effect

---

### Ordering vs Throughput

- Kafka guarantees ordering **only within a partition**
- If strict order is required → fewer partitions → lower scalability
- If order is relaxed → more partitions → higher throughput

This trade-off is fundamental to Kafka design.

---

## 🚀 What KEDA Does

### KEDA Responsibilities

- Monitors Kafka lag
- Exposes lag as an external metric
- Automatically creates and manages an HPA
- Scales consumers up and down (including scale-to-zero)

### What KEDA Does Not Do

- Does not change Kafka partitioning
- Does not bypass consumer group rules
- Does not guarantee higher throughput on its own

KEDA **reacts** to Kafka behavior; it does not replace Kafka design decisions.

---

## ⚖️ Trade-offs (Summary)

### Scaling Bounded by Partitions

- ✅ Predictable behavior
- ❌ Hard limit on consumer parallelism

### Increasing Partitions

- ✅ Improves scalability
- ❌ Makes ordering and rebalancing more complex

### KEDA vs Manual Scaling

- KEDA enables event-driven scaling
- Manual HPA relies on CPU/memory
- KEDA simplifies operations but still requires correct Kafka design

---

## 🧪 Running the Project

### Prerequisites

- Docker
- kubectl
- Kind
- Helm

---

### Start the Environment

```bash
make up
```

This command:

- Creates a Kind cluster (if needed)
- Sets an explicit Kubernetes context
- Installs Kafka (Strimzi) and KEDA
- Deploys consumers and autoscaling resources

---

### Observe Autoscaling

Watch consumer pods being created in real time:

```bash
kubectl -n kafka get pods -l app=kafka-consumer -w
```

Check HPA behavior:

```bash
kubectl -n kafka get hpa
```

---

### Start Producing Events (new terminal)

```bash
make producer
```

This will:

- Create a Python virtual environment
- Install dependencies
- Resolve Kafka Node IP + NodePort
- Start producing events

---

### Tear Down

```bash
make down
```

Removes the local cluster and all resources without affecting other Kubernetes contexts.

---

## 🧠 Lessons Learned

- Kafka scalability is **bounded by partitions**, not compute
- Autoscaling consumers without enough partitions is ineffective
- KEDA simplifies event-driven scaling but is not a silver bullet
- Proper Kafka topic design matters more than autoscaling logic
- Observability (lag, HPA events, rebalances) is essential
- Local environments can closely resemble production setups

---

## 📈 Applicability Beyond This Project

The concepts explored here apply broadly to:

- Event-driven microservices
- Streaming data pipelines
- MLOps workflows
- Financial and real-time systems

The same trade-offs apply regardless of downstream systems (databases, analytics engines, etc.).

---

## 🧩 Final Notes

This project focuses on **understanding system behavior**, not just deployment mechanics. The documented trade-offs and design decisions reflect challenges commonly faced in production Kafka + Kubernetes environments.
