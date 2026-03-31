# CIS 395 Monitoring Stack - Architecture Document

## 1. Service Stack Overview

### Why a Monitoring Stack?

The Prometheus + Grafana + Alertmanager + Node Exporter stack was selected for this project based on several strategic factors that align with course objectives:

**Well-Documented Ecosystem:** This stack is production-proven and extensively documented with active community support. Both Prometheus and Grafana have comprehensive official documentation, making it accessible for learning yet deep enough for advanced exploration.

**Clear Multi-Tier Architecture:** The stack naturally decomposes into distinct tiers:
- **Collection Tier** (Node Exporter): Exposes infrastructure metrics
- **Processing Tier** (Prometheus): Aggregates and stores time-series data
- **Alerting Tier** (Alertmanager): Routes and manages alerts
- **Presentation Tier** (Grafana): Visualizes data and creates dashboards
- **Access Tier** (Nginx): Manages external access and security

This separation of concerns demonstrates modern distributed systems design principles.

**Infrastructure-Focused Rather Than Application-Focused:** Unlike application monitoring (APM) tools, this stack focuses on infrastructure health-CPU, memory, disk, network, service availability. This aligns perfectly with the course's emphasis on infrastructure as code and DevOps practices.

**Aligns with Course Objectives:** The architecture exercises multiple Session concepts: containerization, networking, storage, secrets management, and deployment patterns. It demonstrates real-world infrastructure monitoring challenges and solutions.

### Target Use Case

This stack is designed to address the following production scenario:

> A mid-sized organization needs to monitor the health of distributed servers and services. Operations teams require real-time dashboards to detect performance degradation, historical trend analysis to plan capacity, and proactive alerting to prevent service outages. The solution must be self-hosted for data privacy, scalable to additional infrastructure, and manageable by a small ops team.

In this scenario:
- Node Exporter runs on each infrastructure server, exposing host metrics
- Prometheus scrapes metrics every 15 seconds, creating a historical time-series database
- Alertmanager processes Prometheus alerts and routes notifications to PagerDuty, email, or Slack
- Grafana provides operational visibility through customizable dashboards
- Nginx ensures all external traffic is encrypted and routed securely

---

## 2. Component Architecture

### Service Overview and Relationships

#### Prometheus (Metrics Collection and Time-Series Database)
**Role:** Central metrics collection and storage engine

Prometheus operates as a pull-based metrics system. It maintains a TSDB (time-series database) that stores all collected metrics with millisecond-level timestamps. Every 15 seconds (configurable scrape interval), Prometheus pulls metrics from configured targets via HTTP GET requests to their `/metrics` endpoints.

**Key Responsibilities:**
- Scrapes metrics from Node Exporter (9100) and Grafana (3000, internal metrics)
- Stores metrics in compressed time-series format on persistent volume
- Evaluates recording rules and alert rules every 15 seconds
- Routes alerts to Alertmanager when thresholds are breached
- Exposes metrics API on port 9090 for Grafana to query

**Configuration:** Read-only mount of `prometheus.yml` (scrape targets, alert rules)

#### Grafana (Visualization Frontend)
**Role:** Metrics visualization and dashboard platform

Grafana is the user-facing interface for the monitoring stack. It connects to Prometheus as a datasource (via HTTP at `http://prometheus:9090`) and transforms raw time-series data into human-readable visualizations: line graphs, heat maps, gauges, and stat panels.

**Key Responsibilities:**
- Queries Prometheus API for time-series data
- Renders interactive dashboards with variable support
- Manages alert notifications (receives from Alertmanager)
- Stores dashboard definitions, user accounts, and plugins in local SQLite database
- Exposes web UI on port 3000

**Connectivity:** Bridges frontend (external) and backend (internal) networks to receive external traffic and query backend services

#### Alertmanager (Alert Routing and Notification)
**Role:** Intelligent alert deduplication, grouping, and routing

Alertmanager receives raw alerts from Prometheus and applies sophisticated routing logic. It groups related alerts, deduplicates duplicates, silences expected maintenance windows, and routes notifications to external systems.

**Key Responsibilities:**
- Receives alerts from Prometheus via HTTP POST to `/api/v1/alerts`
- Groups and deduplicates alerts based on routing rules
- Applies silences (manual suppression of known issues)
- Routes notifications to multiple receivers: email, Slack, PagerDuty, etc.
- Stores state of silences and notification history on persistent volume
- Exposes web UI on port 9093 for managing silences

**Configuration:** Read-only mount of `alertmanager.yml` (routing rules, notification channels)

#### Node Exporter (Host Metrics Exposure)
**Role:** Infrastructure metrics collection agent

Node Exporter is a lightweight daemon that runs on each monitored host and exposes comprehensive system metrics in Prometheus text format. It collects data from `/proc` and `/sys` Linux kernel interfaces, presenting them in a standardized format.

**Key Responsibilities:**
- Exposes host metrics at `http://localhost:9100/metrics`
- Collects: CPU usage, memory, disk I/O, network interfaces, load average, file descriptors
- Runs as DaemonSet in Kubernetes (one per node) or as separate container per host
- Minimal overhead (~10-20 MB memory)
- No configuration required-exposes metrics with sensible defaults

**Network:** Deployed in backend network; Prometheus scrapes internally

#### Nginx (Reverse Proxy and Ingress)
**Role:** External traffic routing, TLS termination, access control

Nginx serves as the external ingress point for the entire monitoring stack. It handles:
- TLS/SSL termination (single certificate management point)
- Path-based routing to internal services (Grafana, Prometheus, Alertmanager)
- Security headers and rate limiting
- Reverse proxy protocol translation

**Key Responsibilities:**
- Listens on 0.0.0.0:80 and 0.0.0.0:443 (external network)
- Routes `/grafana/` → `http://grafana:3000/`
- Routes `/prometheus/` → `http://prometheus:9090/`
- Routes `/alertmanager/` → `http://alertmanager:9093/`
- Enforces HTTPS with self-signed or let's Encrypt certificates
- Implements security headers (X-Frame-Options, Content-Security-Policy, etc.)
- Denies direct backend access from external sources

**Configuration:** Read-only mount of `nginx.conf` and TLS certificates from `nginx_certs` volume

### Service Relationships Diagram

```
External Users (Internet)
         ↓
    [Nginx:443/80]
    (TLS termination)
    /
    ├─→ [Grafana:3000] ← [Prometheus:9090]
    ├─→ [Prometheus:9090]
    └─→ [Alertmanager:9093]

Within Backend:
    [Prometheus] scrapes [Node Exporter:9100]
    [Prometheus] sends alerts → [Alertmanager:9093]
    [Grafana] queries [Prometheus:9090]
    [Alertmanager] routes to [Email/Slack/PagerDuty]
```

### Architecture Diagram Reference

See `architecture_diagram.png` for visual representation of all service interactions, network boundaries, and data flow paths.

---

## 3. Technology Stack

### Selected Technologies and Versions

All services use official Docker Hub images with pinned versions for reproducibility and security:

| Service | Image | Version | Rationale |
|---------|-------|---------|-----------|
| Prometheus | `prom/prometheus` | `v2.45.0` | Official Prometheus project image; stable LTS version |
| Grafana | `grafana/grafana` | `10.2.0` | Official Grafana Labs image; UI stability |
| Alertmanager | `prom/alertmanager` | `v0.26.0` | Official Prometheus project image |
| Node Exporter | `prom/node-exporter` | `v1.7.0` | Official Prometheus project image; comprehensive metrics |
| Nginx | `nginx` | `1.25-alpine` | Alpine base for minimal attack surface; widely tested |

**Pinning Strategy:** All versions are pinned to specific releases (not `latest`). This ensures:
- Reproducible deployments across environments
- Predictable security updates (can be applied on schedule)
- Prevention of breaking changes from automatic updates
- Clear audit trail of what version is deployed

### Reverse Proxy Technology: Nginx vs. Traefik

**Decision: Use Nginx instead of Traefik**

While Traefik offers dynamic service discovery and automatic configuration, Nginx was selected because:

**Simplicity for Static Routing:** This project has exactly 3 backend services with predictable routing rules (path-based to Grafana, Prometheus, Alertmanager). Nginx's explicit configuration is clearer for understanding and auditing. Traefik's dynamic discovery adds complexity that isn't needed.

**Operational Familiarity:** Nginx is ubiquitous and familiar to most operations teams. Configuration is straightforward: `server` blocks with `location` directives. This reduces training burden.

**Performance:** Nginx is lighter-weight for a small number of backends. Traefik's Go runtime has higher memory overhead.

**Security Clarity:** With Nginx, every routing rule is explicitly defined in the config file. Traefik's automatic discovery can lead to unexpected routing if services are misconfigured (e.g., wrong labels).

**TLS Management:** Both tools support Let's Encrypt, but Nginx's explicit certificate mounting is more transparent for certificate rotation and audit purposes.

For larger, rapidly-scaling systems with dozens of dynamic services, Traefik would be the better choice. For this infrastructure-focused project, Nginx is ideal.

---

## 4. Network Design

### Network Segmentation Strategy (Session 5 Concepts)

The stack uses two Docker networks to implement security boundaries and control information flow:

#### Frontend Network: `monitoring_frontend` (172.20.1.0/24)
**Purpose:** Services that accept external traffic

**Connected Services:**
- Nginx (exposed externally)
- Grafana (user dashboard access)

**External Access:** Yes-Nginx listens on 0.0.0.0:80 and 0.0.0.0:443

#### Backend Network: `monitoring_backend` (172.20.2.0/24, internal)
**Purpose:** Internal metrics collection and processing

**Connected Services:**
- Prometheus (metrics collection)
- Alertmanager (alert processing)
- Node Exporter (metrics source)
- Grafana (bridges both networks)

**External Access:** No-only reachable from frontend services or other backend services

### Network Topology

```
External Internet (0.0.0.0)
    |
    | Port 80/443
    |
    v
[Nginx] ← Frontend Network (172.20.1.0/24)
    |
    | Port 3000 (internal only)
    |
    v
[Grafana] ← Bridges both networks
    |
    +──────────────────────────────+
    |                              |
    | Backend Network (172.20.2.0/24)
    |       (internal only)
    v
[Prometheus]
    |
    +─→ [Node Exporter:9100]
    +─→ [Alertmanager:9093]

```

### Port Assignments Table

| Service | Port | Network(s) | Access | Purpose |
|---------|------|-----------|--------|---------|
| Nginx | 80 | Host bridge | External | HTTP redirect to HTTPS |
| Nginx | 443 | Host bridge | External | TLS-encrypted external access |
| Grafana | 3000 | Frontend + Backend | Internal (via Nginx from ext) | Web UI for dashboards |
| Prometheus | 9090 | Backend only | Internal | Metrics scraping and API |
| Alertmanager | 9093 | Backend only | Internal | Alert ingestion and routing |
| Node Exporter | 9100 | Backend only | Internal | Host metrics endpoint |

### Traffic Flow and Service Communication

#### External User to Grafana
1. User opens `https://monitoring.example.com/grafana/`
2. Browser connects to Nginx:443
3. Nginx terminates TLS, verifies certificate
4. Nginx reverse-proxies request to `http://grafana:3000/` (internal)
5. Grafana renders dashboard, returns to user via Nginx

#### Prometheus Metrics Collection
1. Prometheus (backend network) detects scrape time (every 15s)
2. Prometheus connects to `http://node-exporter:9100/metrics`
3. Node Exporter responds with metric text
4. Prometheus parses metrics, stores in TSDB
5. Cycle repeats

#### Alert Processing Pipeline
1. Prometheus evaluates alert rules, detects threshold breach
2. Prometheus HTTP-POSTs alerts to `http://alertmanager:9093/api/v1/alerts`
3. Alertmanager receives alerts, evaluates routing rules
4. Alertmanager sends notification to configured receiver (Slack, email, etc.)
5. Alertmanager stores alert state for deduplication

#### Grafana Querying Metrics
1. User clicks graph on Grafana dashboard
2. Grafana JavaScript queries Grafana backend at `/api/datasources`
3. Grafana backend queries Prometheus: `http://prometheus:9090/api/v1/query_range`
4. Prometheus returns time-series data in JSON format
5. Grafana renders visualization

### Security Boundaries

**Principle: Defense in Depth**

- **External Boundary:** Only Nginx ports (80, 443) are accessible from the internet. All other ports are behind Docker's internal networking.
- **Backend Isolation:** The backend network is completely internal-no external routing to Prometheus, Alertmanager, or Node Exporter.
- **Grafana Bridge:** Grafana is intentionally connected to both networks, acting as a controlled gateway. Users cannot bypass Grafana to access backend metrics directly.
- **TLS Encryption:** All external communication (Nginx → external users) is encrypted. Internal communication (Nginx → Grafana → Prometheus) uses unencrypted HTTP, acceptable because traffic is confined to Docker bridge networks on a single host.

### Network Topology Diagram Reference

See `network_topology.png` for visual representation of network segmentation, IP ranges, port assignments, and traffic flow.

---

## 5. Storage Design

### Volume Strategy (Session 4 Concepts)

The stack uses four Docker named volumes to persist critical data across container restarts:

#### prometheus_data Volume
**Content:** Prometheus time-series database (TSDB)

**Size Estimate:** ~1 GB per week of metrics from 10 hosts (configurable retention)

**Configuration:**
- Mount point: `/prometheus` inside container
- Retention: 15 days (after 15 days, oldest metrics are deleted)
- Compression: Prometheus automatically compacts old blocks
- Read/Write: Read-write by Prometheus process

**Persistence Requirement:** CRITICAL-contains the entire metrics history. Loss results in complete data loss.

**Config Mount:** `prometheus.yml` mounted read-only from `./config/prometheus.yml` to `/etc/prometheus/prometheus.yml`

#### grafana_data Volume
**Content:** Grafana dashboard definitions, user accounts, plugins, SQLite database

**Size Estimate:** ~100 MB for typical setup (dashboards + plugins)

**Configuration:**
- Mount point: `/var/lib/grafana` inside container
- Contains: SQLite database (users, org settings), dashboard JSON, plugin data
- Read/Write: Read-write by Grafana process

**Persistence Requirement:** Important-contains all dashboard definitions and user configurations. Loss requires recreating dashboards and users.

**Config Mount:** Provisioning configs mounted read-only from `./config/grafana/provisioning/` to `/etc/grafana/provisioning/` for automatic dashboard/datasource creation

#### alertmanager_data Volume
**Content:** Alert state, silences, notification history

**Size Estimate:** ~10-50 MB (state is relatively small)

**Configuration:**
- Mount point: `/alertmanager` inside container
- Contains: Active silences (user-created notification suppressions), alert group state for deduplication
- Read/Write: Read-write by Alertmanager process

**Persistence Requirement:** Important-preserves user-created silences across restarts. Loss means alerts re-fire and silences reset.

**Config Mount:** `alertmanager.yml` mounted read-only from `./config/alertmanager.yml` to `/etc/alertmanager/alertmanager.yml`

#### nginx_certs Volume
**Content:** TLS certificates and private keys

**Size Estimate:** ~50 KB (PEM-encoded certificate + key)

**Configuration:**
- Mount point: `/etc/nginx/certs` inside container
- Contains: `server.crt` (certificate) and `server.key` (private key)
- Read/Write: Read-only by Nginx process; written manually by administrator during setup
- Permissions: 0600 on key file (readable only by Nginx user)

**Persistence Requirement:** CRITICAL-loss of private key cannot be recovered; certificate must be regenerated.

**Management:**
- Self-signed certificate generated during setup: `openssl req -x509 -newkey rsa:2048 -keyout server.key -out server.crt -days 365 -nodes`
- Or: provision Let's Encrypt certificate via certbot into this volume

### Volume Backup Approach

**Backup Strategy:** Docker volumes are backed up using host-level filesystem snapshots combined with service-level consistency checks.

**Backup Components:**

1. **Backup Script** (`backup.sh`):
   - Executed manually or via cron
   - Stops services to ensure data consistency
   - Copies volumes to timestamped backup directory
   - Restarts services
   - Compresses backups with gzip
   - Removes backups older than 7 days

2. **Backup Destinations:**
   - Local: `/data/backups/monitoring/` on host
   - Remote: (Optional) S3 or rsync to off-site storage

3. **Retention Policy:** 7-day rotation
   - Daily backups are retained for 7 days
   - Older backups are automatically purged
   - Space calculation: 7 days × ~1.2 GB/day = ~8.4 GB reserved for backups

4. **Consistency Checks:**
   - Before backup: verify all volumes are mounted
   - After backup: verify backup files are not corrupted
   - Test restore: monthly test restore to verify backup integrity

**Backup Content:**
```
/data/backups/monitoring/
├── 2026-03-15_010000/
│   ├── prometheus_data.tar.gz
│   ├── grafana_data.tar.gz
│   ├── alertmanager_data.tar.gz
│   └── nginx_certs.tar.gz
├── 2026-03-16_010000/
│   ├── prometheus_data.tar.gz
│   ├── grafana_data.tar.gz
│   ├── alertmanager_data.tar.gz
│   └── nginx_certs.tar.gz
└── ...
```

---

## 6. Security Considerations

### Credential Management

**Problem:** Services require credentials (Grafana admin password, Alertmanager SMTP password, etc.) without storing plaintext in config files.

**Solution Layers:**

1. **Development/Testing (.env file):**
   - Store credentials in `.env` file (git-ignored)
   - Docker Compose reads via `env_file: .env`
   - Example: `GRAFANA_ADMIN_PASSWORD=mySecurePassword123`
   - **Never committed** to version control

2. **Docker Secrets (Swarm):**
   - For Docker Swarm deployments, store secrets in Docker secret manager
   - Service definition references `${DOCKER_SECRET_PASSWORD}`
   - Docker automatically injects credentials at runtime
   - Credentials never visible in container inspect, logs, or process listing

3. **Kubernetes Secrets (K8s):**
   - For Kubernetes deployments (Level 3), use Secrets API
   - Store credentials in `Secret` resource with base64 encoding
   - Mount as volumes at runtime: `secretKeyRef`
   - RBAC restricts which Pods can access specific Secrets

**Specific Credentials:**
```
GRAFANA_ADMIN_PASSWORD      → Grafana admin login
GRAFANA_SECURITY_ADMIN_USER → Grafana admin username
ALERTMANAGER_SLACK_URL      → Slack webhook for notifications
ALERTMANAGER_EMAIL_AUTH_PASSWORD → SMTP server password
```

### Principle of Least Privilege

**1. Read-Only Config Mounts:**
All configuration files are mounted read-only, preventing containers from accidentally modifying their own configuration:
```yaml
volumes:
  - ./config/prometheus.yml:/etc/prometheus/prometheus.yml:ro
  - ./config/grafana/provisioning/:/etc/grafana/provisioning/:ro
```

**2. Non-Root Containers:**
Where possible, services run as unprivileged users:
- Grafana runs as `grafana:grafana` (UID 472)
- Prometheus runs as `nobody` or unprivileged user (UID 65534)
- Node Exporter runs as `root` (required to read `/proc` and `/sys`), but exposes metrics only on 127.0.0.1 or constrained network

**3. Backend Network Isolation:**
Services on the backend network cannot accept external traffic. Prometheus and Alertmanager cannot be accessed from the internet, even if someone obtains network access to the Docker host.

**4. Volume Permissions:**
- Config volumes: owned by service user, 0755 directories, 0644 files
- Data volumes: owned by service user, 0700 directories, 0600 sensitive files
- Certificates: `nginx` user, 0600 on private key

### Attack Surface Minimization

**1. Exposed Ports:** Only Nginx (80, 443) is exposed.
- Prevents direct access to Prometheus (could allow metric injection or tampering)
- Prevents direct access to Alertmanager (could allow alert manipulation)
- Prevents direct access to Grafana (forces authentication via Nginx)

**2. Internal Backend Network:** All backend services communicate over Docker's internal bridge, not the host network.
- Eavesdropping requires access to Docker daemon on the host
- Cannot be intercepted from external network

**3. TLS Encryption:** All external traffic is encrypted with TLS.
- Protects credentials transmitted to Grafana login
- Prevents man-in-the-middle attacks
- Certificate pinning can be added for additional protection

**4. Security Headers via Nginx:**
```nginx
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Content-Security-Policy "default-src 'self'" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
```
These headers prevent clickjacking, XSS, and other web attacks.

**5. Secrets Not Logged:**
- Docker Compose excludes passwords from log output
- Grafana logs are monitored to prevent credential leakage
- Alert notifications are sanitized before logging

---

## 7. Scalability Analysis

### Horizontal Scalability

**Grafana Scalability:**
Grafana is stateless except for its SQLite database. Multiple Grafana instances can be deployed behind a load balancer:
- Each instance queries the same Prometheus datasource
- Dashboard definitions are shared via NFS-mounted `grafana_data` volume
- Users are authenticated against shared SQLite database
- Horizontal scaling: 1 → 5 instances for load distribution

**Node Exporter Scalability:**
Designed to run on every monitored host:
- In Docker Compose: deploy as separate container per host
- In Kubernetes: DaemonSet deployment (automatically schedules one Pod per Node)
- In production clusters: DaemonSet scales to thousands of nodes with no reconfiguration

**Alertmanager Scalability:**
Typically remains single-instance, but can be clustered for high availability:
- Multiple Alertmanager instances synchronize state via gossip protocol
- Alerts are deduplicated across cluster instances
- Load balancer routes incoming alerts to any cluster member

### Vertical Scalability

**Prometheus Scaling Up:**
Prometheus benefits significantly from increased resources:
- **Memory:** Larger memory = higher cardinality metrics, longer retention
  - 2 GB: ~500k metric series, 7-day retention
  - 8 GB: ~2M metric series, 30-day retention
  - 16 GB: ~5M metric series, 60+ day retention
- **CPU:** More CPU = faster query evaluation, faster rule evaluation
- **Disk:** Faster disk = quicker metric writes, reduced query latency
- **Resource Limits:** Set via Docker Compose or Kubernetes resource requests/limits

**Grafana Scaling Up:**
- **Memory:** Larger memory = better dashboard rendering performance, more concurrent users
- **CPU:** More CPU = faster query response, smoother dashboard interactions
- **Typical Resources:** 512 MB memory, 0.5 CPU sufficient for <100 concurrent users

**Node Exporter Scaling Up:**
- Minimal resources: runs in <20 MB memory
- No scaling needed-lightweight by design

### Bottlenecks and Limitations

**1. Single-Instance Prometheus:**
Current architecture has one Prometheus instance. Bottlenecks occur at:
- **Time-Series Cardinality:** Prometheus can handle ~1-10M metric series
- **Query Load:** Complex queries on large dataset become slow
- **Retention:** 15-day retention limits historical analysis

**Solutions:**
- **Prometheus Federation:** Deploy multiple Prometheus instances per region, parent instance scrapes aggregates
- **Thanos:** Long-term storage backend for Prometheus, enables multi-instance scaling
- **Remote Write:** Stream metrics to InfluxDB Cloud, Cortex, or similar for unlimited scaling

**2. Grafana Dashboard Rendering:**
- Rendering complex dashboards with 100+ panels can be slow
- Mitigation: optimize dashboard design, use variables to reduce scope

**3. Alertmanager Notification Delivery:**
- If notification system (Slack, email) is slow, alerts queue internally
- Mitigation: configure notification retry backoff, use reliable notification services

### Growth Potential and Expansion

**Add More Exporters:**
- MySQL Exporter: database metrics
- Redis Exporter: caching layer metrics
- Custom Exporter: application-specific metrics via Prometheus SDK
- Simply add to `prometheus.yml` scrape targets

**Remote Storage:**
- Send metrics to long-term storage (Thanos, S3, InfluxDB Cloud)
- Enables retention beyond 15 days without growing local disk
- Enables querying historical data years in the past

**Multi-Environment Monitoring:**
- Deploy separate Prometheus per environment (dev, staging, prod)
- Grafana connects to multiple Prometheus datasources
- Cross-environment dashboards for comparing metrics

**Kubernetes Migration (Level 3):**
- Leverage Kubernetes Deployments for multi-replica services
- Use StatefulSets for Prometheus with persistent volume claims
- NetworkPolicies replace Docker bridge isolation
- Horizontal Pod Autoscaling (HPA) based on resource usage

---

## 8. Production Roadmap

This project is designed as a progressive learning path, with clear milestones and escalating complexity.

### Level 1: Basic Monitoring (Complete)
- Single-host Docker Compose deployment
- Prometheus metrics collection
- Grafana basic dashboards
- Alertmanager with email notifications
- All services behind Nginx reverse proxy
- Self-signed TLS certificates
- Manual backup procedure

### Level 2: Robust Operations (Current Target)
**Focus:** Production readiness, operational maturity, and disaster recovery

**Additions:**
- **Nginx TLS with Let's Encrypt:** Automated certificate renewal via certbot
- **Backup Automation:** Daily backup via cron, 7-day retention policy
- **Backup Testing:** Monthly restore drills to verify backup integrity
- **Logging Integration:** Service logs collected to centralized location (ELK stack or Loki)
- **Monitoring Dashboards:** Monitor the monitor-Prometheus metrics on Grafana
- **Security Hardening:** Security headers in Nginx, network policy rules, secret management
- **Runbooks:** Operational documentation for common procedures (add exporter, increase retention, rotate certificates)

**Deliverables:**
- `backup_recovery.md`: Backup/restore procedures
- `operations_guide.md`: Running and maintaining the stack
- `troubleshooting.md`: Common issues and solutions
- `docker-compose.yml` with production settings (resource limits, restart policies)

### Level 3: Kubernetes Deployment
**Focus:** Cloud-native operations, auto-scaling, and high availability

**Kubernetes Resources:**
- **Deployments:** Grafana, Alertmanager (replicas for HA)
- **StatefulSets:** Prometheus (persistent state)
- **DaemonSets:** Node Exporter (one per Kubernetes Node)
- **Services:** ClusterIP (internal), LoadBalancer (external for Nginx)
- **ConfigMaps:** Prometheus, Alertmanager, Nginx, Grafana configs
- **Secrets:** Database passwords, SMTP credentials, TLS certificates
- **PersistentVolumeClaims (PVCs):** Storage for Prometheus, Grafana, Alertmanager
- **StorageClass:** Dynamic provisioning of persistent volumes
- **NetworkPolicies:** Pod-to-pod network segmentation (replaces Docker bridge networks)
- **Ingress:** Replace Nginx Pod with Ingress controller, route external traffic
- **HorizontalPodAutoscaler (HPA):** Auto-scale Grafana based on CPU/memory usage

**Operational Improvements:**
- **Self-Healing:** Kubernetes automatically restarts failed Pods
- **Rolling Updates:** Update services without downtime
- **Resource Limits:** CPU and memory constraints prevent resource exhaustion
- **Multi-Node Deployment:** Services span multiple physical nodes for resilience
- **Namespace Isolation:** Monitoring stack in dedicated namespace with RBAC

**Deployment Command:**
```bash
kubectl apply -f k8s/
```

**Deliverables:**
- `k8s/namespace.yaml`: Kubernetes namespace
- `k8s/configmap.yaml`: Prometheus, Alertmanager, Nginx configs
- `k8s/secret.yaml`: TLS certificates, database passwords
- `k8s/prometheus-statefulset.yaml`: Prometheus StatefulSet with PVC
- `k8s/grafana-deployment.yaml`: Grafana Deployment with PVC
- `k8s/alertmanager-deployment.yaml`: Alertmanager Deployment with PVC
- `k8s/node-exporter-daemonset.yaml`: Node Exporter DaemonSet
- `k8s/nginx-deployment.yaml`: Nginx Deployment (or Ingress)
- `k8s/services.yaml`: ClusterIP and LoadBalancer services
- `k8s/networkpolicies.yaml`: Pod network isolation
- `k8s/hpa.yaml`: Auto-scaling policies

---

## Conclusion

This monitoring stack demonstrates fundamental DevOps principles: separation of concerns, defense in depth, infrastructure as code, and operational observability. Starting with a simple Docker Compose deployment (Level 1), it scales to production-grade operations (Level 2) with backup/recovery procedures, and ultimately to cloud-native Kubernetes deployment (Level 3) with auto-scaling and high availability.

The architecture balances simplicity with sophistication-beginners can understand the individual services and networking concepts, while advanced students can explore security, scalability, and cloud-native operations.
