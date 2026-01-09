# Kafka + KEDA Autoscaling on Kubernetes

### Local (Kind) and Cloud (EKS via Terraform)

![Kafka KEDA Autoscaling Demo](./docs/demo.gif)

## 📌 Summary

This project demonstrates an **event-driven autoscaling architecture** using **Apache Kafka**, **Kubernetes**, and **KEDA**, where **Kafka consumer lag** is used as the scaling signal to automatically adjust the number of consumer pods.

The project supports **two execution modes**:

- **Local Kubernetes using Kind** (fast, reproducible, recruiter-friendly)
- **AWS EKS using Terraform** (production-oriented, infrastructure-as-code)

Beyond deployment, the focus is on **understanding real-world constraints**:

- Kafka partitioning limits
- Consumer group behavior
- KEDA and HPA interaction
- Trade-offs between ordering, throughput, and scalability

---

## 🎯 Objectives

- Demonstrate Kafka-based autoscaling using KEDA
- Explore Kafka consumer group scalability limits
- Show how HPA reacts to external (event-driven) metrics
- Provide both **local** and **cloud** deployment options
- Document architectural decisions and trade-offs

---

## 🏗️ Architecture Overview

```
Producer (Job / Python)
   |
   v
Kafka (Strimzi on Kubernetes)
   |
   v
Kafka Consumers (Deployment)
   |
   v
KEDA → HPA → Pod autoscaling based on Kafka lag
```

### Components

| Component       | Purpose                                  |
| --------------- | ---------------------------------------- |
| Kafka (Strimzi) | Event streaming platform                 |
| Producer        | Generates load (Job or manual execution) |
| Consumer        | Processes Kafka events                   |
| KEDA            | Converts Kafka lag into external metrics |
| HPA             | Scales consumer pods                     |
| Kind            | Local Kubernetes cluster                 |
| EKS             | Managed Kubernetes on AWS                |
| Terraform       | Infrastructure provisioning (EKS)        |

---

## ⚙️ Kafka Scaling Fundamentals

### Partitions Define Scalability

- Kafka topics are divided into **partitions**
- In a consumer group:
  - **One partition → one consumer**
  - A partition is never processed by more than one consumer

**Maximum parallelism = number of partitions**

Example:

- 6 partitions → max 6 consumers
- Scaling beyond that has no effect

---

### Ordering vs Throughput

- Kafka guarantees **ordering only within a partition**
- Fewer partitions:
  - ✅ Stronger ordering
  - ❌ Lower throughput
- More partitions:
  - ✅ Higher scalability
  - ❌ Rebalancing overhead, ordering complexity

This trade-off is **fundamental to Kafka design**, not a KEDA limitation.

---

## 🚀 What KEDA Does (and Does Not Do)

### What KEDA Does

- Monitors Kafka consumer lag
- Exposes lag as an external metric
- Creates and manages an HPA automatically
- Scales consumers up and down (including scale-to-zero)

### What KEDA Does NOT Do

- Does not increase Kafka partitions
- Does not bypass consumer group rules
- Does not guarantee higher throughput on its own

KEDA **reacts to Kafka behavior** — it does not replace Kafka design decisions.

---

## ⚖️ Trade-offs (Summary)

### Scaling Bounded by Partitions

- ✅ Predictable behavior
- ❌ Hard cap on parallelism

### Increasing Partitions

- ✅ Enables higher throughput
- ❌ Increases rebalancing and operational complexity

### KEDA vs Manual HPA

- KEDA enables **event-driven scaling**
- CPU/memory-based HPA is reactive and indirect
- KEDA is powerful, but only with correct Kafka design

---

## 🧪 Running the Project

This project can be executed in **two environments**:

- **Local (Kind)** → recommended for evaluation and demos
- **AWS EKS (Terraform)** → production-oriented setup

---

## 🧰 Prerequisites (All Environments)

- Docker
- kubectl
- Helm
- Make

---

## 🧪 Option 1 — Local Deployment with Kind (Recommended)

### Additional Prerequisite

- Kind

### Start Local Environment

```bash
make up ENV=kind
```

This will:

- Create a Kind cluster (if it does not exist)
- Use an explicit Kubernetes context (no interference with other clusters)
- Install:
  - KEDA
  - Strimzi Kafka Operator
- Deploy:
  - Kafka cluster
  - Kafka topic
  - Consumer deployment
  - KEDA ScaledObject

---

### Observe Autoscaling (Recommended)

In a separate terminal:

```bash
kubectl -n kafka get pods -l app=kafka-consumer -w
```

Check HPA status:

```bash
kubectl -n kafka get hpa
```

---

### Start Producing Events

```bash
make producer
```

This will:

- Deploy a Kafka producer **as a Kubernetes Job**
- Generate enough events to create Kafka lag
- Trigger KEDA-driven autoscaling

This approach allows evaluators to **visually confirm pods scaling in real time**.

---

### Tear Down Local Environment

```bash
make down ENV=kind
```

Safely deletes only the Kind cluster without touching other contexts.

---

## ☁️ Option 2 — AWS EKS Deployment (Terraform)

This option demonstrates **production-grade infrastructure provisioning** using Terraform.

---

### Additional Prerequisites

- AWS CLI
- Terraform
- An AWS account with permissions to create:
  - EKS
  - VPC
  - IAM
  - Load Balancers
  - EBS CSI resources

---

### AWS Credentials

Configure AWS credentials locally:

```bash
aws configure
```

or using environment variables:

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_DEFAULT_REGION=us-west-2
```

---

### Terraform Configuration

Terraform files are located under:

```
terraform/
├── modules/
├── outputs.tf
├── provider.tf
├── terraform.tfvars.example
├── variables
```

Create your own tfvars file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Example configuration:

```hcl
cidr_block   = "10.0.0.0/16"
project_name = "jr-portfolio"
region       = "us-west-2"

tags = {
  Project: "jr-portfolio"
}
```

> ⚠️ `*.tfvars` files are intentionally **not committed** to the repository.

---

### Create EKS Cluster

```bash
make up ENV=eks
```

This will:

- Run `terraform init` and `terraform apply`
- Provision AWS infrastructure
- Configure kubectl context automatically
- Deploy Kafka, KEDA, consumers, and autoscaling resources

---

### Tear Down EKS Environment

```bash
make down ENV=eks
```

⚠️ This will **destroy all AWS resources** created by Terraform.

---

## 🧠 Lessons Learned (Condensed)

- Kafka scalability is **bounded by partitions**
- Autoscaling without enough partitions is ineffective
- KEDA simplifies scaling but does not remove Kafka constraints
- Partition strategy matters more than autoscaling logic
- Rebalancing and lag visibility are critical for tuning
- Local Kind environments can closely resemble production

---

## 📈 Applicability Beyond This Project

These concepts apply broadly to:

- Event-driven microservices
- Streaming data pipelines
- Financial and real-time systems
- MLOps and data ingestion workloads

---

## 🧩 Final Notes

This project emphasizes **system behavior and design reasoning**, not just deployment mechanics.  
The documented decisions and trade-offs reflect challenges commonly faced in **real Kafka + Kubernetes production environments**.
