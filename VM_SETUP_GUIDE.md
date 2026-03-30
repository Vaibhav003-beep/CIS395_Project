# VM Setup & Deployment - Step-by-Step Personal Guide

> **This guide is for YOU (Vaibhav) — it walks through everything you need to do
> on your lab VM to get this project running and submitted. This is NOT the
> README or the architecture document; those are already in the repo.**

---

## Table of Contents

1. [Before You Start — What's Already Done](#1-before-you-start--whats-already-done)
2. [Accessing Your Lab VM](#2-accessing-your-lab-vm)
3. [Setting Up the VM Environment](#3-setting-up-the-vm-environment)
4. [Cloning and Configuring the Repository](#4-cloning-and-configuring-the-repository)
5. [Level 1 — Docker Compose Deployment](#5-level-1--docker-compose-deployment)
6. [Level 2 — Production Hardening (Nginx + TLS)](#6-level-2--production-hardening-nginx--tls)
7. [Level 3 — Kubernetes Deployment](#7-level-3--kubernetes-deployment)
8. [Testing & Verification Checklist](#8-testing--verification-checklist)
9. [Git Commits & Submission](#9-git-commits--submission)
10. [Troubleshooting Common VM Issues](#10-troubleshooting-common-vm-issues)

---

## 1. Before You Start — What's Already Done

All project files have been drafted for you. Here's what exists:

| Directory | Contents |
|-----------|----------|
| `project/docker/` | `docker-compose.yml`, `.env.example`, configs, scripts |
| `project/nginx/` | `nginx.conf`, `Dockerfile` (reverse proxy + TLS) |
| `project/k8s/` | All Kubernetes manifests (Level 3) |
| `project/docs/` | `architecture.md`, diagrams, `deployment_guide.md`, `backup_recovery.md` |
| `project/README.md` | Complete README per course requirements |

**What you still need to do:**
- Push these files to **your** GitLab repo
- Actually run and test everything on the lab VM
- Make meaningful commits as you go (this is graded — 5 points)
- Verify every service works before submitting

---

## 2. Accessing Your Lab VM

### 2.1 Connect via SSH

```bash
# Replace {username} with your UFV username
ssh {username}@sc-gitlab.ufv.ca
# Or use the lab VM address provided in class
```

If your lab uses a web-based console (e.g., Proxmox, vSphere), open the
console from the course portal and log in with your lab credentials.

### 2.2 Verify VM Basics

Once logged in, run these quick checks:

```bash
# Check OS version
cat /etc/os-release

# Check available disk space (need ~20 GB free)
df -h /

# Check available memory (need ~4 GB)
free -h

# Check if you have sudo access
sudo whoami
```

> **If disk or memory is low**, talk to your instructor before proceeding.

---

## 3. Setting Up the VM Environment

### 3.1 Install Docker (if not already installed)

```bash
# Update packages
sudo apt update && sudo apt upgrade -y

# Install Docker dependencies
sudo apt install -y apt-transport-https ca-certificates curl gnupg lsb-release

# Add Docker's official GPG key
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg

# Add Docker repository
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install Docker Engine + Compose plugin
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

# Add your user to the docker group (so you don't need sudo every time)
sudo usermod -aG docker $USER

# IMPORTANT: Log out and back in for group change to take effect
exit
# Then SSH back in
```

### 3.2 Verify Docker Installation

```bash
docker --version          # Should show 20.10+ or newer
docker compose version    # Should show v2.x
docker run hello-world    # Quick sanity check
```

### 3.3 Install kubectl (for Level 3)

```bash
# Download kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"

# Install it
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Verify
kubectl version --client
```

### 3.4 Install Minikube or k3s (for Level 3)

**Option A — Minikube (recommended for lab VMs):**
```bash
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube

# Start a cluster (use docker driver)
minikube start --driver=docker --memory=3072 --cpus=2

# Verify
kubectl get nodes
```

**Option B — k3s (lightweight, if Minikube doesn't work):**
```bash
curl -sfL https://get.k3s.io | sh -

# k3s puts kubeconfig at a different path
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
kubectl get nodes
```

### 3.5 Install Git (if needed)

```bash
sudo apt install -y git
git config --global user.name "Your Name"
git config --global user.email "your.email@student.ufv.ca"
```

---

## 4. Cloning and Configuring the Repository

### 4.1 Set Up Your GitLab Repo

```bash
# Clone your assigned repo
git clone https://sc-gitlab.ufv.ca/202601cis395on1/{username}/project.git
cd project
```

### 4.2 Copy Project Files Into the Repo

If you downloaded the project files to your local machine first, you can
`scp` them to the VM:

```bash
# From your LOCAL machine (not the VM):
scp -r project/* {username}@{vm-address}:~/project/
```

Or if you have the files on the VM already, just copy them into the cloned
repo directory.

### 4.3 Create the .env File

```bash
cd docker

# Copy the template
cp .env.example .env

# Generate a secure password and edit the file
SECURE_PASS=$(openssl rand -base64 16)
echo "Generated password: $SECURE_PASS"

# Edit .env with your preferred editor
nano .env
# OR
vi .env
```

**Update these values in `.env`:**
```
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=<paste your generated password here>
```

> **IMPORTANT:** Never commit the `.env` file. It should already be in `.gitignore`.

### 4.4 Create .gitignore

```bash
# In the project root, create/verify .gitignore
cat > ../.gitignore << 'EOF'
# Environment files with secrets
.env
docker/.env

# Backup data
backups/

# OS files
.DS_Store
Thumbs.db

# Editor files
*.swp
*.swo
*~
.vscode/
.idea/
EOF
```

### 4.5 Make Your First Commit

```bash
cd ~/project
git add -A
git status  # Review what's being added — make sure .env is NOT listed
git commit -m "Initial project structure: monitoring stack with Prometheus, Grafana, Alertmanager, Node Exporter"
git push origin main
```

---

## 5. Level 1 — Docker Compose Deployment

### 5.1 Start the Stack

```bash
cd ~/project/docker

# Option A: Use the init script (does everything for you)
chmod +x scripts/init.sh scripts/backup.sh
bash scripts/init.sh

# Option B: Manual startup
docker compose up -d
```

### 5.2 Check Service Status

```bash
# View running containers
docker compose ps

# Expected output — all services should show "healthy" or "running":
#   monitoring-prometheus      running (healthy)
#   monitoring-grafana         running (healthy)
#   monitoring-alertmanager    running (healthy)
#   monitoring-node-exporter   running
#   monitoring-nginx           running (healthy)
```

### 5.3 Test Each Service

```bash
# Prometheus
curl -s http://localhost:9090/-/healthy
# Expected: "Prometheus Server is Healthy."

# Grafana
curl -s http://localhost:3000/api/health
# Expected: {"commit":"...","database":"ok","version":"10.4.1"}

# Alertmanager
curl -s http://localhost:9093/-/healthy
# Expected: "OK"

# Node Exporter (check a metric exists)
curl -s http://localhost:9100/metrics | head -5
```

### 5.4 Verify in Browser

If you can access the VM's IP from your browser:

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | `http://<VM_IP>:3000` | admin / (your .env password) |
| Prometheus | `http://<VM_IP>:9090` | None |
| Alertmanager | `http://<VM_IP>:9093` | None |

**In Grafana:**
1. Log in with admin credentials
2. Go to **Dashboards** → Browse → **Monitoring** folder
3. Open "Node Exporter - Host Metrics" dashboard
4. Verify you see CPU, memory, disk, and network panels with live data

### 5.5 Commit Level 1 Progress

```bash
cd ~/project
git add -A
git commit -m "Level 1: Docker Compose deployment verified — all services healthy"
git push origin main
```

---

## 6. Level 2 — Production Hardening (Nginx + TLS)

The Nginx reverse proxy is already included in the docker-compose.yml and
will start automatically with the stack. Here's how to verify it works.

### 6.1 Verify TLS is Working

```bash
# Test HTTPS (use -k to accept self-signed cert)
curl -kI https://localhost/
# Expected: HTTP/2 301 or 200

# Test redirect from HTTP to HTTPS
curl -I http://localhost/
# Expected: 301 redirect to https://
```

### 6.2 Verify Path-Based Routing

```bash
# Grafana via Nginx
curl -ks https://localhost/grafana/api/health
# Expected: {"commit":"...","database":"ok",...}

# Prometheus via Nginx
curl -ks https://localhost/prometheus/-/healthy
# Expected: "Prometheus Server is Healthy."

# Alertmanager via Nginx
curl -ks https://localhost/alertmanager/-/healthy
# Expected: "OK"
```

### 6.3 Verify Security Headers

```bash
curl -ksI https://localhost/grafana/ | grep -iE "x-frame|x-content|x-xss|strict-transport|content-security|referrer"
```

You should see headers like:
```
X-Frame-Options: SAMEORIGIN
X-Content-Type-Options: nosniff
X-XSS-Protection: 1; mode=block
Strict-Transport-Security: max-age=31536000; includeSubDomains
```

### 6.4 Test Backup Script

```bash
cd ~/project/docker
chmod +x scripts/backup.sh
bash scripts/backup.sh

# Check backup was created
ls -la ../backups/
```

### 6.5 Commit Level 2 Progress

```bash
cd ~/project
git add -A
git commit -m "Level 2: Production hardening verified — Nginx TLS, security headers, backup scripts"
git push origin main
```

---

## 7. Level 3 — Kubernetes Deployment

### 7.1 Make Sure Your Cluster is Running

```bash
# Minikube
minikube status
# OR
kubectl get nodes
# Should show at least one node in "Ready" state
```

### 7.2 Update Kubernetes Secrets

Before deploying, update the secrets with your actual credentials:

```bash
# Encode your credentials
echo -n "admin" | base64
# Output: YWRtaW4=

echo -n "your-secure-password" | base64
# Output: (your encoded password)

# Edit the secrets file and replace the placeholder values
cd ~/project
nano k8s/secrets.yaml
```

### 7.3 Deploy Step by Step

```bash
# 1. Create the namespace
kubectl apply -f k8s/base/namespace.yaml

# 2. Apply secrets
kubectl apply -f k8s/secrets.yaml

# 3. Apply all base manifests (deployments, services, configmaps, PVCs)
kubectl apply -f k8s/base/

# 4. (Optional) Apply ingress
kubectl apply -f k8s/ingress.yaml
```

### 7.4 Verify the Deployment

```bash
# Check all pods are running
kubectl get pods -n monitoring
# All pods should show Running and 1/1 READY

# Check services
kubectl get svc -n monitoring
# Look for NodePort services for external access

# Check PVCs are bound
kubectl get pvc -n monitoring

# Check logs if any pod isn't starting
kubectl logs -n monitoring <pod-name>

# Describe a pod for detailed status
kubectl describe pod -n monitoring <pod-name>
```

### 7.5 Access Services via NodePort

```bash
# Get the Minikube IP (if using Minikube)
minikube ip

# Or get the node IP
kubectl get nodes -o wide
```

| Service | Access Method |
|---------|---------------|
| Grafana | `http://<NODE_IP>:30030` |
| Prometheus | `http://<NODE_IP>:30090` |
| Alertmanager | `kubectl port-forward svc/alertmanager -n monitoring 9093:9093` then `http://localhost:9093` |

### 7.6 Verify Grafana Can Reach Prometheus

1. Open Grafana in your browser
2. Go to **Configuration** → **Data Sources**
3. Click on "Prometheus"
4. Click **Save & Test** — should show "Data source is working"

### 7.7 Commit Level 3 Progress

```bash
cd ~/project
git add -A
git commit -m "Level 3: Kubernetes deployment verified — all pods running, services accessible"
git push origin main
```

---

## 8. Testing & Verification Checklist

Run through this checklist before submitting. **Every item here maps to grading criteria.**

### Level 1 (50 points)

- [ ] `docker compose up -d` starts all services without errors
- [ ] `docker compose ps` shows all containers healthy/running
- [ ] Prometheus scrapes all targets (check Prometheus → Status → Targets)
- [ ] Grafana dashboard shows live metrics (CPU, memory, disk, network)
- [ ] Alertmanager is reachable and shows configured routes
- [ ] Node Exporter metrics visible at `:9100/metrics`
- [ ] Architecture document is complete (3–5 pages) in `docs/architecture.md`
- [ ] Architecture diagram exists (`docs/architecture_diagram.png`)
- [ ] Network topology diagram exists (`docs/network_topology.png`)
- [ ] Deployment guide exists (`docs/deployment_guide.md`)
- [ ] Two Docker networks are configured (frontend + backend)
- [ ] Backend network is internal (no external access)
- [ ] Persistent volumes are defined for all stateful services
- [ ] Health checks defined for all services
- [ ] Resource limits set for all services

### Level 2 (17 points)

- [ ] Nginx reverse proxy serves HTTPS on port 443
- [ ] HTTP (port 80) redirects to HTTPS
- [ ] Path-based routing works (/grafana, /prometheus, /alertmanager)
- [ ] Security headers are present in responses
- [ ] No hardcoded secrets in docker-compose.yml (uses .env)
- [ ] Backup script runs successfully
- [ ] Backup recovery documented in `docs/backup_recovery.md`
- [ ] Docker logs accessible via `docker compose logs`

### Level 3 (13 points)

- [ ] All pods in "Running" state in monitoring namespace
- [ ] Services expose applications (NodePort works)
- [ ] PVCs are Bound
- [ ] ConfigMaps contain service configuration
- [ ] Secrets store credentials (not plaintext in manifests)
- [ ] Resource limits and requests set on all pods
- [ ] Liveness/readiness probes configured

### Repository (15 points)

- [ ] Files in correct directory structure per spec
- [ ] At least 5+ meaningful commits with descriptive messages
- [ ] README.md is complete
- [ ] .env is NOT committed (check with `git log --all --full-history -- docker/.env`)

---

## 9. Git Commits & Submission

### Commit Strategy (5 points for commit progression)

The grading rubric allocates 5 points for "meaningful commits throughout
development." Here's a suggested commit progression:

```
1. "Initial project structure: monitoring stack scaffolding"
2. "Add Docker Compose configuration with multi-tier networking"
3. "Add Prometheus, Grafana, and Alertmanager configurations"
4. "Add architecture documentation and network diagrams"
5. "Level 1: Docker Compose deployment verified — all services healthy"
6. "Level 2: Add Nginx reverse proxy with TLS and security headers"
7. "Level 2: Add backup/recovery scripts and documentation"
8. "Level 3: Add Kubernetes manifests for monitoring stack"
9. "Level 3: Kubernetes deployment verified — all pods running"
10. "Final review: update README with verification results"
```

> Don't commit everything at once. The grading rubric explicitly scores
> commit progression.

### Final Submission

```bash
# Make sure everything is pushed
git status
git push origin main

# Verify on GitLab that all files are present at:
# https://sc-gitlab.ufv.ca/202601cis395on1/{username}/project
```

---

## 10. Troubleshooting Common VM Issues

### Docker Issues

**"Cannot connect to Docker daemon"**
```bash
sudo systemctl start docker
sudo systemctl enable docker
```

**"Permission denied" when running docker**
```bash
sudo usermod -aG docker $USER
# Then log out and back in
```

**Port already in use**
```bash
# Find what's using the port
sudo lsof -i :9090
# Kill it or change the port mapping in docker-compose.yml
```

**Containers keep restarting**
```bash
docker compose logs <service-name>
# Check for configuration errors
```

### Kubernetes Issues

**Pod stuck in "Pending"**
```bash
kubectl describe pod <pod-name> -n monitoring
# Usually means insufficient resources — check node capacity
```

**Pod in "CrashLoopBackOff"**
```bash
kubectl logs <pod-name> -n monitoring
# Check for config errors, wrong image tags, or missing secrets
```

**PVC stuck in "Pending"**
```bash
kubectl get storageclass
# Minikube should have a default storageclass
# If not: minikube addons enable default-storageclass
```

**Service not reachable via NodePort**
```bash
# Check firewall
sudo ufw status
sudo ufw allow 30030/tcp
sudo ufw allow 30090/tcp

# Or on Minikube
minikube service grafana-external -n monitoring --url
```

### Network Issues

**Containers can't communicate**
```bash
# Inspect the networks
docker network ls
docker network inspect monitoring-stack_frontend
docker network inspect monitoring-stack_backend

# Make sure services are on the correct networks
docker inspect monitoring-prometheus | grep -A 20 Networks
```

**Prometheus can't scrape targets**
```bash
# Open Prometheus → Status → Targets
# If targets are "down", check:
# 1. Network connectivity between containers
# 2. Target hostname matches container name
# 3. Target port is correct
docker exec monitoring-prometheus wget -qO- http://node-exporter:9100/metrics | head
```

### TLS / Certificate Issues

**Browser shows "NET::ERR_CERT_AUTHORITY_INVALID"**
This is expected with self-signed certificates. Click "Advanced" →
"Proceed to localhost (unsafe)" to continue.

**curl fails with certificate error**
Always use the `-k` flag with self-signed certs:
```bash
curl -k https://localhost/grafana/
```

---

## Quick Reference Card

```
# Start everything (Level 1 + Level 2)
cd ~/project/docker && docker compose up -d

# Stop everything
docker compose down

# Stop and remove all data (DESTRUCTIVE)
docker compose down -v

# View logs
docker compose logs -f              # All services
docker compose logs -f prometheus   # Specific service

# Restart a single service
docker compose restart grafana

# Run backup
bash scripts/backup.sh

# Kubernetes deploy (Level 3)
kubectl apply -f ../k8s/base/namespace.yaml
kubectl apply -f ../k8s/secrets.yaml
kubectl apply -f ../k8s/base/
kubectl get pods -n monitoring
```
