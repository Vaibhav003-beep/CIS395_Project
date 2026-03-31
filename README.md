# Monitoring Stack: Prometheus + Grafana + Alertmanager + Node Exporter

**Student Name:** Vaibhav Datta
**Course:** CIS 395 — Virtualization and Cloud Infrastructure
**Scenario:** 3.1.3 Monitoring Stack

---

## Project Overview

This project deploys a production-grade monitoring stack consisting of Prometheus, Grafana, Alertmanager, and Node Exporter across three deployment levels: Docker Compose (Level 1), production hardening with Nginx and TLS (Level 2), and Kubernetes orchestration (Level 3).

The stack provides comprehensive infrastructure observability — collecting system metrics, visualizing them through dashboards, and routing alerts based on configurable thresholds.

---

## Architecture Overview

The stack implements a **multi-tier architecture** with clear separation of concerns:

```
Frontend Tier (Client-Facing):
  - Nginx      — Reverse proxy with TLS termination and path-based routing
  - Grafana    — Dashboard and visualization interface

Backend Tier (Data Processing):
  - Prometheus      — Metrics database and scrape engine
  - Alertmanager    — Alert routing and notification management
  - Node Exporter   — Host-level system metrics provider
```

**Network Segmentation:**
- `frontend` network — Nginx and Grafana; externally accessible
- `backend` network — Prometheus, Alertmanager, Node Exporter; internal only (no external access)

For diagrams, see `docs/architecture_diagram.png` and `docs/network_topology.png`.

---

## Prerequisites

- Docker 20.10+
- Docker Compose v2.x
- kubectl (Level 3 only)
- Minikube or equivalent Kubernetes cluster (Level 3 only)
- Minimum 4 GB RAM, 20 GB disk space
- Ports 80, 443, 3000, 9090, 9093, 9100 available

---

## Level 1: Docker Compose Deployment

### Setup

```bash
git clone https://sc-gitlab.ufv.ca/202601cis395on1/vaibhav.datta/project.git
cd project/docker
cp .env.example .env
# Edit .env and set GRAFANA_ADMIN_PASSWORD
docker compose up -d
```

### Verify

```bash
docker compose ps
# All services should show healthy/running

docker exec monitoring-prometheus wget -qO- http://localhost:9090/-/healthy
# → Prometheus Server is Healthy.

curl http://localhost:3000/api/health
# → {"database":"ok","version":"10.4.1"}
```

### Service URLs (Level 1)

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | `http://localhost:3000` | admin / (see .env) |
| Prometheus | `http://localhost:9090` | None |
| Alertmanager | `http://localhost:9093` | None |

---

## Level 2: Production Hardening

### Features Implemented

- Nginx reverse proxy with TLS termination (self-signed certificate)
- HTTP → HTTPS redirect
- Path-based routing: `/grafana`, `/prometheus`, `/alertmanager`
- Security headers: `X-Frame-Options`, `X-Content-Type-Options`, `Strict-Transport-Security`
- Secrets managed via `.env` file — no credentials in `docker-compose.yml`
- Centralized logging via Docker stdout
- Health checks on all services
- Automated backup and recovery scripts

### Verify TLS and Routing

```bash
curl -k https://localhost/grafana/
curl -k https://localhost/prometheus/-/healthy
curl -k https://localhost/alertmanager/
```

### Verify Security Headers

```bash
curl -k -I https://localhost/grafana/
# Expected: X-Frame-Options: DENY
#           X-Content-Type-Options: nosniff
#           Strict-Transport-Security: max-age=31536000
```

### Backup

```bash
cd docker
bash scripts/backup.sh
# Backups saved to docker/backups/
```

Backups include Prometheus data, Grafana data, Alertmanager data, and all configuration files. See `docs/backup_recovery.md` for recovery procedures.

---

## Level 3: Kubernetes Deployment

### Setup

```bash
# 1. Create namespace
kubectl apply -f k8s/base/namespace.yaml

# 2. Apply secrets (base64-encoded credentials)
kubectl apply -f k8s/secrets.yaml

# 3. Deploy all resources
kubectl apply -f k8s/base/

# 4. Apply ingress (optional)
kubectl apply -f k8s/ingress.yaml
```

### Verify

```bash
kubectl get pods -n monitoring
# All pods: Running, 1/1 Ready

kubectl get svc -n monitoring
# ClusterIP (internal) + NodePort (external) services present

kubectl get pvc -n monitoring
# All PVCs: Bound
```

### Service URLs (Level 3 — NodePort)

| Service | NodePort | URL |
|---------|----------|-----|
| Grafana | 30030 | `http://<NodeIP>:30030` |
| Prometheus | 30090 | `http://<NodeIP>:30090` |
| Alertmanager | — | `kubectl port-forward svc/alertmanager -n monitoring 9093:9093` |

Get node IP: `minikube ip` or `kubectl get nodes -o wide`

---

## Implemented Features

### Level 1 — Docker Compose Foundation
- Multi-container Docker Compose deployment
- Multi-tier networking (frontend + backend networks)
- Backend network marked `internal` (no external access)
- Persistent volumes for Prometheus, Grafana, and Alertmanager
- Health checks on all services
- CPU and memory resource limits per service
- Environment variable configuration via `.env`
- Initialization script (`scripts/init.sh`)
- Service discovery via Docker DNS

### Level 2 — Production Hardening
- Nginx reverse proxy with TLS termination
- Self-signed certificate (365-day validity)
- Path-based routing for all three services
- Security headers (CSP, HSTS, X-Frame-Options, X-Content-Type-Options)
- No hardcoded credentials anywhere in compose files
- Centralized logging via Docker stdout
- Automated backup script with retention policy (last 7 backups)
- Documented recovery procedures

### Level 3 — Kubernetes Orchestration
- Deployments for Prometheus, Grafana, Alertmanager
- DaemonSet for Node Exporter (runs on every node)
- ClusterIP Services for internal pod communication
- NodePort Services for external access
- ConfigMaps for all service configuration
- Secrets for sensitive credentials
- PersistentVolumeClaims for stateful data (Prometheus 5Gi, Grafana 2Gi, Alertmanager 1Gi)
- Ingress for TLS and path-based routing
- Resource limits and requests on all pods
- Liveness and readiness probes

---

## Service Access Reference

| Service | Level 1 | Level 2 | Level 3 | Credentials |
|---------|---------|---------|---------|-------------|
| Grafana | `http://localhost:3000` | `https://localhost/grafana` | `http://<NodeIP>:30030` | admin / (see .env) |
| Prometheus | `http://localhost:9090` | `https://localhost/prometheus` | `http://<NodeIP>:30090` | None |
| Alertmanager | `http://localhost:9093` | `https://localhost/alertmanager` | port-forward | None |
| Node Exporter | Internal only | Internal only | Internal only | None |

---

## Known Limitations

- **Self-Signed TLS**: Browser warnings expected on HTTPS connections. Production deployments require CA-signed certificates.
- **Single Prometheus Instance**: No high availability. Production would require Prometheus federation or Thanos.
- **Alertmanager Webhooks**: Webhook receiver uses placeholder configuration. Real endpoints must be configured in `alertmanager.yml`.
- **Host-Path Storage**: Persistent volumes use local storage (Level 1/2). Production requires networked storage (NFS, Ceph, or cloud provider).
- **Certificate Rotation**: Self-signed certificates require manual renewal after 365 days.
- **Resource Limits**: Conservative defaults set for lab environment. Adjust for production workloads.

---

## Documentation

| File | Description |
|------|-------------|
| `docs/architecture.md` | Full architecture document (3–5 pages) |
| `docs/architecture_diagram.png` | Component and network diagram |
| `docs/network_topology.png` | Network segmentation diagram |
| `docs/deployment_guide.md` | Detailed deployment instructions |
| `docs/backup_recovery.md` | Backup and recovery procedures |
