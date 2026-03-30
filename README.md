# Monitoring Stack: Prometheus + Grafana + Alertmanager + Node Exporter

## Service Stack Description

This project implements a comprehensive **Monitoring Stack** consisting of:
- **Prometheus**: Time-series database and metrics collection engine
- **Grafana**: Metrics visualization and dashboard platform
- **Alertmanager**: Alert routing and notification management
- **Node Exporter**: Infrastructure metrics exporter for system-level monitoring

**Selected Scenario:** 3.1.3 Monitoring Stack

**Purpose:** Infrastructure monitoring, metrics collection, visualization, and alerting across containerized environments. This stack enables comprehensive observability of system performance, resource utilization, and service health with multi-level deployment options.

## Architecture Overview

The monitoring stack implements a **multi-tier architecture** with clear separation of concerns:

```
Frontend Tier (Client-Facing):
  - Nginx (Reverse Proxy with TLS termination)
  - Grafana (Dashboard and visualization interface)

Backend Tier (Data Processing):
  - Prometheus (Metrics database and scraper)
  - Alertmanager (Alert management engine)
  - Node Exporter (System metrics provider)
```

**Network Architecture:**
- **Frontend Network**: Hosts Nginx and Grafana, provides public-facing services
- **Backend Network**: Isolated network for Prometheus, Alertmanager, and Node Exporter communication

For detailed architecture diagram, see `docs/architecture_diagram.png`.

The two Docker networks enable security segmentation and allow backend services to communicate privately while the frontend tier controls external access.

## Prerequisites

- **Docker**: Version 20.10 or higher
- **Docker Compose**: Version 2.x or higher
- **kubectl**: Required for Level 3 (Kubernetes) deployment
- **System Resources**: Minimum 4GB RAM, 20GB disk space
- **Network**: Ports 80, 443, 3000, 9090, 9093, 9100 available
- **OS**: Linux, macOS, or Windows with Docker Desktop

## Level 1: Docker Compose Deployment

### Quick Start

1. **Clone the repository**
   ```bash
   git clone <repository-url>
   cd Project_janzen
   ```

2. **Navigate to Docker directory**
   ```bash
   cd project/docker
   ```

3. **Configure environment variables**
   ```bash
   cp .env.example .env
   ```
   Edit `.env` with your preferred credentials:
   ```
   GRAFANA_ADMIN_PASSWORD=YourSecurePassword
   PROMETHEUS_RETENTION=15d
   ```

4. **Initialize (Optional)**
   ```bash
   bash scripts/init.sh
   ```
   This script automates credential configuration and network setup.

5. **Deploy services**
   ```bash
   docker compose up -d
   ```

6. **Verify deployment**
   ```bash
   docker compose ps
   docker compose logs -f
   ```
   Wait for health checks to pass (all services showing "healthy").

### Access Services

| Service | URL | Port |
|---------|-----|------|
| Grafana | `http://localhost:3000` | 3000 |
| Prometheus | `http://localhost:9090` | 9090 |
| Alertmanager | `http://localhost:9093` | 9093 |

Default Grafana credentials: `admin` / (check `.env` for password)

## Level 2: Production Hardening

### Features

- **Nginx Reverse Proxy**: Centralized entry point with TLS termination
- **TLS Encryption**: Self-signed certificate for HTTPS support
- **Path-Based Routing**: Services accessible via `https://localhost/grafana`, `https://localhost/prometheus`, `https://localhost/alertmanager`
- **Security Headers**: HTTP security headers (CSP, X-Frame-Options, etc.) implemented
- **Secrets Management**: Credentials stored in `.env` file, not in `docker-compose.yml`
- **Centralized Logging**: All services output to Docker stdout for log collection
- **Health Checks**: All services configured with liveness probes
- **Backup & Recovery**: Automated backup scripts available

### Deployment Steps

1. **Enable Nginx in docker-compose.yml**
   ```yaml
   services:
     nginx:
       build: ./nginx
       ports:
         - "80:80"
         - "443:443"
       depends_on:
         - grafana
         - prometheus
         - alertmanager
   ```

2. **Generate self-signed certificate**
   ```bash
   cd nginx
   bash scripts/generate_cert.sh
   ```

3. **Start production stack**
   ```bash
   docker compose up -d
   ```

4. **Verify TLS termination**
   ```bash
   curl -k https://localhost/grafana/
   curl -k https://localhost/prometheus/api/v1/status/runtimeinfo
   curl -k https://localhost/alertmanager/
   ```

5. **Check security headers**
   ```bash
   curl -k -I https://localhost/grafana/
   ```
   Expected headers:
   - `X-Frame-Options: DENY`
   - `X-Content-Type-Options: nosniff`
   - `Strict-Transport-Security: max-age=31536000`

### Backup & Recovery

**Create backup:**
```bash
bash docker/scripts/backup.sh
```

Backups include:
- Grafana dashboards and datasources
- Prometheus time-series data
- Alertmanager configuration

See `docs/backup_recovery.md` for detailed recovery procedures.

## Level 3: Kubernetes Deployment

### Prerequisites

- Kubernetes cluster (1.20+)
- kubectl configured with cluster access
- Persistent Volume storage available
- 2GB+ available cluster resources

### Deployment Steps

1. **Create monitoring namespace**
   ```bash
   kubectl apply -f k8s/base/namespace.yaml
   ```

2. **Configure secrets**
   ```bash
   # Update k8s/secrets.yaml with base64-encoded credentials
   echo -n 'YourGrafanaPassword' | base64
   ```

   Edit `k8s/secrets.yaml` with encoded values, then apply:
   ```bash
   kubectl apply -f k8s/secrets.yaml
   ```

3. **Deploy base resources**
   ```bash
   kubectl apply -f k8s/base/
   ```
   This includes:
   - ConfigMaps (Prometheus, Grafana, Alertmanager configs)
   - Deployments (Prometheus, Grafana, Alertmanager)
   - Services (ClusterIP for internal, NodePort for external)
   - PersistentVolumeClaims (data persistence)

4. **Deploy Ingress (optional)**
   ```bash
   kubectl apply -f k8s/ingress.yaml
   ```
   Enables TLS and hostname-based routing.

5. **Verify deployment**
   ```bash
   kubectl get pods -n monitoring
   kubectl get svc -n monitoring
   kubectl get pvc -n monitoring
   ```

   Wait for all pods to show `Running` and `Ready 1/1`.

### Access Services (NodePort)

| Service | NodePort | Access |
|---------|----------|--------|
| Grafana | 30030 | `http://<NodeIP>:30030` |
| Prometheus | 30090 | `http://<NodeIP>:30090` |
| Alertmanager | 30093 | `http://<NodeIP>:30093` |

Find node IP:
```bash
kubectl get nodes -o wide
```

## Implemented Features

### Level 1: Docker Compose Foundation
- Multi-container Docker Compose deployment
- Multi-tier networking (frontend and backend networks)
- Persistent volumes for data durability
- Health checks on all services
- Resource limits (CPU/memory) per service
- Service configuration via environment variables
- Initialization scripts for setup automation
- Service discovery via Docker DNS

### Level 2: Production Hardening
- Nginx reverse proxy with TLS termination
- Self-signed certificate generation
- Path-based routing configuration
- Security headers (CSP, HSTS, X-Frame-Options, etc.)
- Secrets management via .env file
- Docker secret files for sensitive data
- Centralized logging via Docker stdout
- Health monitoring and automated recovery
- Backup and recovery scripts
- Network segmentation with firewall rules

### Level 3: Kubernetes Orchestration
- Kubernetes Deployments for stateless services
- DaemonSet for Node Exporter (one per node)
- ClusterIP Services for internal communication
- NodePort Services for external access
- ConfigMaps for configuration management
- Secrets for sensitive data
- PersistentVolumeClaims for stateful data
- Ingress for advanced routing and TLS
- Resource limits and requests
- Liveness and readiness probes
- StatefulSet considerations for Prometheus

## Service Access Information

| Service | Internal URL | External URL (L1/L2) | Default Credentials |
|---------|--------------|----------------------|---------------------|
| Grafana | `grafana:3000` | `http://localhost:3000` (L1) / `https://localhost/grafana` (L2) | admin / (see .env) |
| Prometheus | `prometheus:9090` | `http://localhost:9090` (L1) / `https://localhost/prometheus` (L2) | None (unauthenticated) |
| Alertmanager | `alertmanager:9093` | `http://localhost:9093` (L1) / `https://localhost/alertmanager` (L2) | None (unauthenticated) |
| Node Exporter | `node-exporter:9100` | Not exposed | None (internal only) |

**Grafana Credentials:**
- Default username: `admin`
- Password: Defined in `.env` file (`GRAFANA_ADMIN_PASSWORD`)
- First login: Prompted to change password

## Known Limitations

- **Self-Signed TLS**: Browser displays security warnings for HTTPS connections (Level 2). Production requires CA-signed certificates.
- **Alertmanager Webhooks**: Webhook receiver is placeholder configuration. Update `alertmanager.yml` with actual webhook endpoints.
- **Single Prometheus Instance**: Current setup uses single Prometheus instance (no High Availability). Production requires Prometheus federation or HA setup.
- **Node Exporter Permissions**: May require elevated privileges on some systems to collect disk I/O and thermal data. Run with `--privileged` flag or mount `/proc` and `/sys`.
- **Storage**: Persistent volumes use host-path storage (Level 1/2). Production requires networked storage (NFS, Ceph, cloud provider).
- **Reverse Proxy**: Nginx supports path-based routing only. Hostname-based routing requires DNS setup.
- **Resource Constraints**: Default resource limits are conservative. Adjust for high-volume metrics collection.
- **No Built-in Replication**: Grafana dashboards and Prometheus data not replicated. Backup regularly.
- **Certificate Rotation**: Self-signed certificates require manual rotation (currently 365-day validity).

## Troubleshooting

### Common Issues

**Services not starting:**
- Check Docker daemon: `docker ps`
- Review logs: `docker compose logs <service-name>`
- Verify .env configuration: `cat .env`

**Health checks failing:**
- Increase timeout in docker-compose.yml
- Check network connectivity: `docker network ls`
- Verify service port bindings: `docker port <container>`

**Kubernetes pod issues:**
- Check pod logs: `kubectl logs -n monitoring <pod-name>`
- Describe pod: `kubectl describe pod -n monitoring <pod-name>`
- Verify persistent volumes: `kubectl get pvc -n monitoring`

For more details, see `docs/deployment_guide.md` and `docs/backup_recovery.md`.

## Next Steps

1. Deploy Level 1 and configure basic monitoring
2. Add Nginx reverse proxy for production (Level 2)
3. Migrate to Kubernetes for scalability (Level 3)
4. Configure custom dashboards in Grafana
5. Set up alerting rules in Prometheus
6. Integrate with external notification systems

---

**Documentation:**
- `docs/architecture_diagram.png` - Visual architecture overview
- `docs/deployment_guide.md` - Comprehensive deployment instructions
- `docs/backup_recovery.md` - Backup and recovery procedures
- `docs/kubernetes_guide.md` - Kubernetes-specific configuration
