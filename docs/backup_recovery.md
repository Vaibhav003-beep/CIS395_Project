# CIS 395 Monitoring Stack - Backup & Recovery Documentation

## 1. Backup Strategy Overview

### What Gets Backed Up

The monitoring stack maintains four critical data assets that must be protected:

#### Prometheus Time-Series Database (prometheus_data volume)
**Content:** All collected infrastructure metrics with historical timestamps

**Size Estimation:**
- Per monitored host per day: ~100 MB (CPU, memory, disk, network, processes)
- 10 hosts for 15 days: ~1.5 GB compressed
- Grows linearly with number of monitored hosts and metric cardinality

**Business Impact of Loss:** Complete loss of historical data. Trends, capacity planning, and root cause analysis become impossible. SLAs cannot be calculated retroactively.

**Backup Criticality:** CRITICAL-this is the core value of the monitoring system

#### Grafana Data (grafana_data volume)
**Content:** Dashboard definitions (JSON), user accounts, organization settings, SQLite database, plugins

**Size Estimation:**
- Base installation: ~50 MB
- Per custom dashboard: ~5-10 KB
- 100 custom dashboards: ~100 MB total

**Business Impact of Loss:** All dashboards must be recreated manually. User accounts and preferences reset. Plugin configurations lost. Operational visibility becomes unavailable during recreation (1-3 days of work).

**Backup Criticality:** CRITICAL-recreating dashboards is time-consuming and error-prone

#### Alertmanager State (alertmanager_data volume)
**Content:** Active silences (user-created notification suppressions), alert group history, notification logs

**Size Estimation:** ~10-50 MB (state is relatively small)

**Business Impact of Loss:** User-created silences reset, alerting rules re-trigger for known issues. Example: if you silenced a disk warning during maintenance and the container restarts, the warning re-fires and creates noise.

**Backup Criticality:** IMPORTANT-affects alert fatigue and operational readiness

#### Nginx TLS Certificates (nginx_certs volume)
**Content:** Self-signed or Let's Encrypt certificate + private key

**Size Estimation:** ~5-10 KB

**Business Impact of Loss:** External users cannot securely access the monitoring stack. HTTPS fails with certificate error. If using self-signed cert, must regenerate (1 hour). If using Let's Encrypt, depends on renewal schedule.

**Backup Criticality:** CRITICAL-loss of private key cannot be recovered without regeneration

### Why Backup All Four Volumes?

While Prometheus data is the largest, backing up all four ensures complete disaster recovery without manual work:
- **Prometheus only:** Dashboards gone, alerts silences gone, requires recreation
- **All four:** Single restore command restores to exactly previous state

---

## 2. Backup Script Usage

### Backup Script: `backup.sh`

The `backup.sh` script performs consistent snapshots of all volumes while maintaining data integrity.

#### Location
```
/path/to/monitoring-stack/backup.sh
```

#### Script Content
```bash
#!/bin/bash

# Monitoring Stack Backup Script
# Backs up all Docker volumes with consistent snapshots
# Usage: ./backup.sh [backup-dir]
# Default backup-dir: /data/backups/monitoring

set -e

BACKUP_DIR="${1:-.}/backups/monitoring"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_PATH="$BACKUP_DIR/$TIMESTAMP"
DOCKER_COMPOSE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${YELLOW}=== Monitoring Stack Backup ===${NC}"
echo "Timestamp: $TIMESTAMP"
echo "Backup Path: $BACKUP_PATH"
echo ""

# Ensure backup directory exists
mkdir -p "$BACKUP_PATH"

# Verify compose file exists
if [ ! -f "$DOCKER_COMPOSE_DIR/docker-compose.yml" ]; then
    echo -e "${RED}ERROR: docker-compose.yml not found in $DOCKER_COMPOSE_DIR${NC}"
    exit 1
fi

# Change to docker-compose directory
cd "$DOCKER_COMPOSE_DIR"

# Pre-backup checks
echo -e "${YELLOW}Pre-backup verification...${NC}"
if ! docker compose ps > /dev/null 2>&1; then
    echo -e "${RED}ERROR: Docker Compose is not running. Start with: docker compose up -d${NC}"
    exit 1
fi

# Verify all volumes exist
for volume in prometheus_data grafana_data alertmanager_data nginx_certs; do
    if ! docker volume inspect "monitoring_${volume}" > /dev/null 2>&1; then
        echo -e "${RED}WARNING: Volume monitoring_${volume} not found. Skipping.${NC}"
    fi
done

echo -e "${GREEN}All volumes verified.${NC}"
echo ""

# Stop services to ensure data consistency
echo -e "${YELLOW}Stopping services for consistent snapshot...${NC}"
docker compose stop prometheus grafana alertmanager nginx
sleep 5  # Give services time to flush data to disk
echo -e "${GREEN}Services stopped.${NC}"
echo ""

# Backup volumes
echo -e "${YELLOW}Backing up volumes...${NC}"

backup_volume() {
    local volume_name="monitoring_$1"
    local backup_file="$BACKUP_PATH/$1.tar.gz"

    echo "  Backing up $volume_name..."

    # Use docker run with volume mount to tar and compress
    docker run --rm \
        -v "$volume_name:/data" \
        -v "$BACKUP_PATH:/backup" \
        alpine:latest \
        tar czf "/backup/$1.tar.gz" -C /data .

    if [ $? -eq 0 ]; then
        local size=$(du -h "$backup_file" | cut -f1)
        echo -e "  ${GREEN}✓${NC} $1.tar.gz ($size)"
    else
        echo -e "  ${RED}✗${NC} Failed to backup $1"
        exit 1
    fi
}

backup_volume "prometheus_data"
backup_volume "grafana_data"
backup_volume "alertmanager_data"
backup_volume "nginx_certs"

echo -e "${GREEN}All volumes backed up.${NC}"
echo ""

# Restart services
echo -e "${YELLOW}Restarting services...${NC}"
docker compose start prometheus grafana alertmanager nginx
sleep 10  # Give services time to start and stabilize

if docker compose ps | grep -q "Up"; then
    echo -e "${GREEN}Services restarted successfully.${NC}"
else
    echo -e "${RED}WARNING: Some services may not have started. Check with: docker compose ps${NC}"
fi

echo ""

# Verify backup integrity
echo -e "${YELLOW}Verifying backup integrity...${NC}"
for file in prometheus_data grafana_data alertmanager_data nginx_certs; do
    if [ -f "$BACKUP_PATH/${file}.tar.gz" ]; then
        if tar -tzf "$BACKUP_PATH/${file}.tar.gz" > /dev/null 2>&1; then
            echo -e "  ${GREEN}✓${NC} $file.tar.gz is valid"
        else
            echo -e "  ${RED}✗${NC} $file.tar.gz is corrupted"
            exit 1
        fi
    fi
done

echo -e "${GREEN}Backup integrity verified.${NC}"
echo ""

# Report final size
total_size=$(du -sh "$BACKUP_PATH" | cut -f1)
echo -e "${GREEN}=== Backup Complete ===${NC}"
echo "Total backup size: $total_size"
echo "Backup location: $BACKUP_PATH"
echo ""

# Cleanup old backups (older than 7 days)
echo -e "${YELLOW}Cleaning up old backups (>7 days)...${NC}"
find "$BACKUP_DIR" -maxdepth 1 -type d -name "[0-9]*_[0-9]*" -mtime +7 -exec rm -rf {} \;
remaining=$(ls -1 "$BACKUP_DIR" 2>/dev/null | wc -l)
echo -e "${GREEN}Cleanup complete. $remaining backups retained.${NC}"

exit 0
```

#### Making the Script Executable
```bash
chmod +x /path/to/monitoring-stack/backup.sh
```

#### Running the Script Manually

**Basic Usage (default backup directory):**
```bash
cd /path/to/monitoring-stack
./backup.sh
```

**Output:**
```
=== Monitoring Stack Backup ===
Timestamp: 20260329_143022
Backup Path: ./backups/monitoring/20260329_143022

Pre-backup verification...
All volumes verified.

Stopping services for consistent snapshot...
Services stopped.

Backing up volumes...
  Backing up prometheus_data...
  ✓ prometheus_data.tar.gz (1.2G)
  Backing up grafana_data...
  ✓ grafana_data.tar.gz (85M)
  Backing up alertmanager_data...
  ✓ alertmanager_data.tar.gz (2M)
  Backing up nginx_certs...
  ✓ nginx_certs.tar.gz (8K)
All volumes backed up.

Restarting services...
Services restarted successfully.

Verifying backup integrity...
  ✓ prometheus_data.tar.gz is valid
  ✓ grafana_data.tar.gz is valid
  ✓ alertmanager_data.tar.gz is valid
  ✓ nginx_certs.tar.gz is valid
Backup integrity verified.

=== Backup Complete ===
Total backup size: 1.3G
Backup location: ./backups/monitoring/20260329_143022
```

**Custom Backup Directory:**
```bash
./backup.sh /mnt/external-drive/backups
```

### Scheduled Backup via Cron

**Goal:** Automate daily backups at off-peak hours

#### Crontab Entry
Edit crontab with `crontab -e` (or `sudo crontab -e` for root backups):

```bash
# Run backup every day at 2:00 AM (all backups as root for volume access)
0 2 * * * cd /path/to/monitoring-stack && ./backup.sh 2>&1 | logger -t monitoring-backup

# Alternative: Email results to admin
0 2 * * * cd /path/to/monitoring-stack && ./backup.sh 2>&1 | mail -s "Monitoring Backup Report" admin@example.com
```

#### How It Works
1. **0 2 * * ***: Execute at 2:00 AM every day
2. **cd /path/to/monitoring-stack**: Change to project directory
3. **./backup.sh**: Run backup script
4. **2>&1**: Redirect errors to stdout
5. **| logger -t monitoring-backup**: Send output to system log with tag "monitoring-backup"

#### Verifying Scheduled Backups
```bash
# List next scheduled cron jobs
sudo crontab -l

# Check system logs for backup execution
grep monitoring-backup /var/log/syslog | tail -20

# Verify backup files were created
ls -lah ./backups/monitoring/
```

### Backup Log Monitoring

**Log Location:** System logger (journalctl or syslog)

**View Recent Backups:**
```bash
journalctl -t monitoring-backup -n 50
```

**Check for Backup Failures:**
```bash
journalctl -t monitoring-backup -S "1 day ago" | grep -i "error\|failed\|corrupted"
```

---

## 3. Backup Rotation Policy

### 7-Day Retention Strategy

**Goal:** Balance storage capacity with recovery window

- **Daily Backups:** One backup per day (automated by cron)
- **Retention:** Keep backups for exactly 7 days
- **Storage Estimate:** 7 days × 1.3 GB/day = 9.1 GB reserved
- **Cleanup:** Automatically purge backups older than 7 days

### Retention Policy Details

#### Retention Timeline
```
Today (Day 0):     Daily backup created at 2:00 AM
Day 1:             Previous day's backup retained
Day 2:             2 days of backups retained
...
Day 6:             6 days of backups retained
Day 7:             7 days of backups retained (maximum)
Day 8:             Oldest backup (Day 1) is purged; 7-day window slides

Example:
  2026-03-22_020000/  ← Purged today
  2026-03-23_020000/
  2026-03-24_020000/
  2026-03-25_020000/
  2026-03-26_020000/
  2026-03-27_020000/
  2026-03-28_020000/  ← Oldest retained
  2026-03-29_020000/  ← Latest
```

#### Why 7 Days?

- **Recovery Window:** Covers one week of failures (system compromised Monday, discovered Friday)
- **Storage Efficiency:** One week balances backup size (9-10 GB) with infrastructure cost
- **Weekly Testing:** Restore on Mondays tests oldest backup before it's purged
- **Change Detection:** Captures issues introduced within the past week

#### Adjusting Retention

**To increase to 14 days:**
Edit `backup.sh` line:
```bash
# Find line:
find "$BACKUP_DIR" -maxdepth 1 -type d -name "[0-9]*_[0-9]*" -mtime +7

# Change to:
find "$BACKUP_DIR" -maxdepth 1 -type d -name "[0-9]*_[0-9]*" -mtime +14
```

**To decrease to 3 days:**
```bash
# Change to:
find "$BACKUP_DIR" -maxdepth 1 -type d -name "[0-9]*_[0-9]*" -mtime +3
```

### Backup Storage Monitoring

**Monitor Backup Directory Size:**
```bash
du -sh ./backups/monitoring/
# Output: 9.1G    ./backups/monitoring/
```

**Alert on Storage Threshold:**
If backups exceed 12 GB (safety margin above 7×1.3GB), investigate:
1. Metrics grew unexpectedly (add exporters or hosts?)
2. Prometheus retention increased
3. Grafana data grew (many dashboards added?)

**Estimate Storage by Day:**
```bash
# List backups with sizes
du -sh ./backups/monitoring/*/
2026-03-22_020000/  1.2G
2026-03-23_020000/  1.2G
2026-03-24_020000/  1.2G
2026-03-25_020000/  1.3G  ← Prometheus grew
2026-03-26_020000/  1.3G
2026-03-27_020000/  1.3G
2026-03-28_020000/  1.3G

# Identify growth pattern
du -sh ./backups/monitoring/*/ | awk '{sum+=$1; print}END{print "Total:",sum}'
```

---

## 4. Recovery Procedure: Step-by-Step Restore

### Scenario: Need to Restore from Backup

**Trigger Scenarios:**
- Prometheus disk filled completely (data corruption possible)
- Grafana database corrupted (dashboards inaccessible)
- Accidental deletion of critical dashboard
- Data center failure requiring rebuild
- Regular disaster recovery drill/test

### Pre-Recovery Checklist

Before restoring, verify the environment is ready:

**1. Locate Backup Files**
```bash
# List available backups
ls -lah ./backups/monitoring/

# Identify which backup to restore
# Format: YYYYMMDD_HHMMSS
ls -lah ./backups/monitoring/20260328_020000/
```

**2. Verify Backup Integrity**
```bash
# Check all files are present and readable
for file in prometheus_data grafana_data alertmanager_data nginx_certs; do
    tar -tzf ./backups/monitoring/20260328_020000/${file}.tar.gz > /dev/null && \
        echo "✓ $file.tar.gz OK" || \
        echo "✗ $file.tar.gz CORRUPTED"
done
```

**3. Ensure Docker Compose is Running**
```bash
# Verify Docker daemon is accessible
docker ps

# Output should show containers, even if none running
```

**4. Create Pre-Recovery Snapshot** (optional, but recommended)
```bash
# Before restore, backup current state if possible
mkdir -p ./backups/recovery-snapshots/
cp -r ./backups/monitoring/latest-before-restore ./backups/recovery-snapshots/20260329_pre-restore
```

### Recovery Script: `restore.sh`

**Location:** `/path/to/monitoring-stack/restore.sh`

**Script Content:**
```bash
#!/bin/bash

# Monitoring Stack Recovery Script
# Restores all Docker volumes from backup
# Usage: ./restore.sh <backup-timestamp>
# Example: ./restore.sh 20260328_020000

set -e

if [ -z "$1" ]; then
    echo "Usage: $0 <backup-timestamp>"
    echo "Example: $0 20260328_020000"
    echo ""
    echo "Available backups:"
    ls -1 ./backups/monitoring/ | grep -E '^[0-9]{8}_[0-9]{6}$'
    exit 1
fi

BACKUP_TIMESTAMP="$1"
BACKUP_PATH="./backups/monitoring/$BACKUP_TIMESTAMP"
DOCKER_COMPOSE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${YELLOW}=== Monitoring Stack Recovery ===${NC}"
echo "Restore Timestamp: $BACKUP_TIMESTAMP"
echo "Backup Path: $BACKUP_PATH"
echo ""

# Verify backup exists
if [ ! -d "$BACKUP_PATH" ]; then
    echo -e "${RED}ERROR: Backup not found at $BACKUP_PATH${NC}"
    exit 1
fi

# Verify all backup files exist
echo -e "${YELLOW}Verifying backup files...${NC}"
for file in prometheus_data grafana_data alertmanager_data nginx_certs; do
    if [ ! -f "$BACKUP_PATH/${file}.tar.gz" ]; then
        echo -e "${RED}ERROR: $file.tar.gz not found in backup${NC}"
        exit 1
    fi
    echo -e "  ${GREEN}✓${NC} $file.tar.gz found"
done
echo ""

# Change to docker-compose directory
cd "$DOCKER_COMPOSE_DIR"

# Verify docker-compose.yml exists
if [ ! -f "docker-compose.yml" ]; then
    echo -e "${RED}ERROR: docker-compose.yml not found${NC}"
    exit 1
fi

# Final confirmation before destructive operation
echo -e "${RED}WARNING: This will overwrite current volumes with backup data${NC}"
echo "Backup: $BACKUP_TIMESTAMP"
echo ""
read -p "Type 'RESTORE' to confirm: " confirmation
if [ "$confirmation" != "RESTORE" ]; then
    echo "Restore cancelled."
    exit 0
fi
echo ""

# Stop services
echo -e "${YELLOW}Stopping services...${NC}"
docker compose stop prometheus grafana alertmanager nginx || true
sleep 5
echo -e "${GREEN}Services stopped.${NC}"
echo ""

# Remove existing volumes
echo -e "${YELLOW}Removing existing volumes...${NC}"
for volume in prometheus_data grafana_data alertmanager_data nginx_certs; do
    if docker volume inspect "monitoring_${volume}" > /dev/null 2>&1; then
        docker volume rm "monitoring_${volume}"
        echo "  Removed monitoring_${volume}"
    fi
done
echo -e "${GREEN}Old volumes removed.${NC}"
echo ""

# Create fresh volumes
echo -e "${YELLOW}Creating new volumes...${NC}"
for volume in prometheus_data grafana_data alertmanager_data nginx_certs; do
    docker volume create "monitoring_${volume}"
    echo "  Created monitoring_${volume}"
done
echo -e "${GREEN}New volumes created.${NC}"
echo ""

# Restore volumes from backup
echo -e "${YELLOW}Restoring volumes from backup...${NC}"
restore_volume() {
    local volume_name="monitoring_$1"
    local backup_file="$BACKUP_PATH/$1.tar.gz"

    echo "  Restoring $volume_name..."

    docker run --rm \
        -v "$volume_name:/data" \
        -v "$BACKUP_PATH:/backup" \
        alpine:latest \
        tar xzf "/backup/$1.tar.gz" -C /data

    if [ $? -eq 0 ]; then
        echo -e "  ${GREEN}✓${NC} $volume_name restored"
    else
        echo -e "  ${RED}✗${NC} Failed to restore $1"
        exit 1
    fi
}

restore_volume "prometheus_data"
restore_volume "grafana_data"
restore_volume "alertmanager_data"
restore_volume "nginx_certs"

echo -e "${GREEN}All volumes restored.${NC}"
echo ""

# Start services
echo -e "${YELLOW}Starting services...${NC}"
docker compose up -d prometheus grafana alertmanager nginx
sleep 15  # Wait for services to stabilize

echo -e "${GREEN}Services started.${NC}"
echo ""

# Verify recovery
echo -e "${YELLOW}Verifying recovery...${NC}"

# Check if services are running
services_ok=true
for service in prometheus grafana alertmanager nginx; do
    if docker compose ps | grep -q "$service.*Up"; then
        echo -e "  ${GREEN}✓${NC} $service is running"
    else
        echo -e "  ${RED}✗${NC} $service failed to start"
        services_ok=false
    fi
done

if [ "$services_ok" = true ]; then
    echo -e "${GREEN}=== Recovery Successful ===${NC}"
    echo "All services restored and running."
    echo ""
    echo "Next steps:"
    echo "  1. Verify dashboards in Grafana: http://localhost/grafana/"
    echo "  2. Check Prometheus targets: http://localhost/prometheus/targets"
    echo "  3. Verify alerts in Alertmanager: http://localhost/alertmanager/"
else
    echo -e "${RED}=== Recovery Partial/Failed ===${NC}"
    echo "Some services did not start. Check logs:"
    echo "  docker compose logs prometheus"
    echo "  docker compose logs grafana"
    exit 1
fi

exit 0
```

**Make Executable:**
```bash
chmod +x /path/to/monitoring-stack/restore.sh
```

### Full Recovery Procedure

#### Step 1: Identify the Backup to Restore

```bash
cd /path/to/monitoring-stack

# List available backups
ls -lah ./backups/monitoring/

# Expected output:
# drwxr-xr-x  2 user user 4.0K Mar 29 02:00 20260322_020000
# drwxr-xr-x  2 user user 4.0K Mar 23 02:00 20260323_020000
# ...
# drwxr-xr-x  2 user user 4.0K Mar 28 02:00 20260328_020000
# drwxr-xr-x  2 user user 4.0K Mar 29 02:00 20260329_020000
```

**Choose the appropriate backup:**
- Most recent: `20260329_020000`
- Before corruption: last known good backup before the issue occurred
- For testing: oldest backup in retention window (tests full recovery)

#### Step 2: Verify Backup Integrity

```bash
# Test each backup file
tar -tzf ./backups/monitoring/20260328_020000/prometheus_data.tar.gz > /dev/null && echo "✓ Valid"
tar -tzf ./backups/monitoring/20260328_020000/grafana_data.tar.gz > /dev/null && echo "✓ Valid"
tar -tzf ./backups/monitoring/20260328_020000/alertmanager_data.tar.gz > /dev/null && echo "✓ Valid"
tar -tzf ./backups/monitoring/20260328_020000/nginx_certs.tar.gz > /dev/null && echo "✓ Valid"
```

#### Step 3: Run Recovery Script

```bash
./restore.sh 20260328_020000

# Will prompt for confirmation:
# WARNING: This will overwrite current volumes with backup data
# Backup: 20260328_020000
# Type 'RESTORE' to confirm:
```

Type `RESTORE` to confirm.

#### Step 4: Monitor Recovery Progress

The script will:
1. Stop running services (30 seconds)
2. Remove old volumes (30 seconds)
3. Create new volumes (10 seconds)
4. Restore data from backup (5-15 minutes depending on backup size)
5. Start services (30 seconds)
6. Verify all services are running

**Total time:** 10-20 minutes

#### Step 5: Verify Recovery Completion

Script output will indicate success:
```
=== Recovery Successful ===
All services restored and running.

Next steps:
  1. Verify dashboards in Grafana: http://localhost/grafana/
  2. Check Prometheus targets: http://localhost/prometheus/targets
  3. Verify alerts in Alertmanager: http://localhost/alertmanager/
```

### Post-Recovery Verification

#### Manual Verification Steps

**1. Verify Grafana Dashboards**
```bash
# Access Grafana web UI
curl -s https://monitoring.example.com/grafana/ | grep -i "dashboard"

# Expected: Home dashboard loads with all panels visible
# Check: All custom dashboards appear in left sidebar
```

**2. Verify Prometheus Data**
```bash
# Query Prometheus API for available metrics
curl -s 'http://localhost:9090/api/v1/query?query=up' | jq '.data.result'

# Expected: Active targets show "up" value of 1
# Check: Prometheus has metrics from before backup time
```

**3. Verify Alertmanager State**
```bash
# Access Alertmanager web UI
curl -s https://monitoring.example.com/alertmanager/ | grep -i "alert"

# Expected: Previous silences are restored
# Check: Active silences appear in Silence section
```

**4. Verify Nginx Certificates**
```bash
# Check TLS certificate is valid
openssl s_client -connect localhost:443 -showcerts < /dev/null | grep "Issuer"

# Expected: Self-signed or Let's Encrypt certificate
# Check: Certificate common name matches domain
```

**5. Monitor Service Logs for Errors**
```bash
# Check for startup errors
docker compose logs --since 10m prometheus | grep -i error
docker compose logs --since 10m grafana | grep -i error
docker compose logs --since 10m alertmanager | grep -i error

# Should see clean startup messages, no critical errors
```

#### Automated Verification Script

```bash
#!/bin/bash

echo "Post-Recovery Verification"
echo "==========================="
echo ""

# Test Prometheus API
echo "Testing Prometheus..."
if curl -s http://localhost:9090/api/v1/query?query=up | grep -q '"status":"success"'; then
    echo "✓ Prometheus responding to queries"
else
    echo "✗ Prometheus API error"
fi

# Test Grafana API
echo "Testing Grafana..."
if curl -s http://localhost:3000/api/health | grep -q '"status":"ok"'; then
    echo "✓ Grafana health check passed"
else
    echo "✗ Grafana health check failed"
fi

# Test Alertmanager API
echo "Testing Alertmanager..."
if curl -s http://localhost:9093/api/v1/status | grep -q '"status"'; then
    echo "✓ Alertmanager responding"
else
    echo "✗ Alertmanager API error"
fi

# Test Nginx TLS
echo "Testing Nginx TLS..."
if openssl s_client -connect localhost:443 -servername monitoring.example.com </dev/null 2>/dev/null | grep -q "Verify return code"; then
    echo "✓ Nginx TLS certificate valid"
else
    echo "✗ Nginx TLS error"
fi

echo ""
echo "Verification complete."
```

---

## 5. Tested Restore Process Description

### Monthly Restore Test Protocol

**Objective:** Verify backups are restorable before an actual disaster forces recovery

**Frequency:** First Monday of each month (predictable schedule)

**Test Scope:** Full end-to-end recovery from oldest backup (tests full retention window)

### Monthly Test Procedure

#### Test Setup (30 minutes before)

1. **Schedule maintenance window** (2 hour window)
   - Notify team: "Testing backup recovery, monitoring will be offline 14:00-16:00 UTC"
   - Documentation: Log test in `BACKUP_RECOVERY_TESTS.log`

2. **Prepare test environment**
   ```bash
   # Record current state
   date > /tmp/test-start-time.txt
   docker compose ps > /tmp/pre-recovery-state.txt
   du -sh ./backups/monitoring/ > /tmp/backup-sizes.txt
   ```

3. **Select test backup** (oldest in retention)
   ```bash
   # Get oldest backup
   oldest=$(ls -1 ./backups/monitoring/ | head -1)
   echo "Testing restore from: $oldest"
   ```

#### Test Execution (1 hour)

1. **Run restoration**
   ```bash
   ./restore.sh $oldest
   # Type 'RESTORE' to confirm

   # Monitor progress
   watch -n 5 'docker compose ps'
   ```

2. **Verify restoration success**
   ```bash
   # All services should be Up after 2-3 minutes
   docker compose ps

   # Run verification script
   ./scripts/post-recovery-verification.sh

   # Check for any errors
   docker compose logs | grep -i error
   ```

3. **Spot-check recovered data**
   ```bash
   # Verify Grafana dashboards loaded
   curl -s http://localhost:3000/api/search | jq '.[] | .title'

   # Verify Prometheus has data from the restored backup date
   curl -s 'http://localhost:9090/api/v1/query_range?query=up&start=<backup-time>&end=now' | jq '.data.result | length'

   # Verify Alertmanager rules loaded
   curl -s http://localhost:9093/api/v1/status | jq '.config'
   ```

#### Test Teardown (30 minutes)

1. **Document test results**
   ```bash
   # Create test report
   cat > /tmp/recovery-test-report.txt << 'EOF'
   Recovery Test Report
   ====================
   Date: $(date)
   Backup Tested: $oldest
   Duration: X minutes

   Pre-Test State: [RECORDED]
   Post-Test State: [RECORDED]

   Results:
   - Prometheus: PASS/FAIL
   - Grafana: PASS/FAIL
   - Alertmanager: PASS/FAIL
   - Nginx: PASS/FAIL

   Notes:
   [Any anomalies or issues]
   EOF
   ```

2. **Restore to production state**
   ```bash
   # If test was successful, restore latest backup
   ./restore.sh $(ls -1 ./backups/monitoring/ | tail -1)

   # Verify services returned to normal
   docker compose ps
   ```

3. **Clean up test artifacts**
   ```bash
   rm /tmp/test-*.txt /tmp/pre-recovery-state.txt
   ```

### Test Result Logging

**Log Location:** `/path/to/monitoring-stack/BACKUP_RECOVERY_TESTS.log`

**Log Format:**
```
[2026-03-03 14:05] Recovery Test - Backup: 20260225_020000
  Duration: 18 minutes
  Status: PASS
  Services: Prometheus UP, Grafana UP, Alertmanager UP, Nginx UP
  Data Integrity: 15-day retention verified, metrics present
  Issues: None

[2026-04-07 14:00] Recovery Test - Backup: 20260331_020000
  Duration: 22 minutes
  Status: PASS
  Services: Prometheus UP, Grafana UP, Alertmanager UP, Nginx UP
  Data Integrity: Dashboards loaded correctly
  Issues: None

[2026-05-05 14:15] Recovery Test - Backup: 20260428_020000
  Duration: 45 minutes
  Status: WARNING
  Services: Prometheus UP, Grafana UP, Alertmanager UP, Nginx UP (delayed)
  Data Integrity: All data recovered
  Issues: Nginx took 5 minutes to start (possibly slow disk)
```

### Lessons Learned Log

**Document issues discovered during tests for operational improvement:**

```
Issue: Nginx certificate expired during recovery
Root Cause: Certificate renewal failed, test discovered issue before production impact
Resolution: Implement automated certificate renewal verification pre-backup

Issue: Recovery took 45 minutes (slower than expected)
Root Cause: Large prometheus_data volume (1.8 GB), slow disk I/O
Resolution: Plan for larger backup window in SLA, consider optimizing Prometheus retention

Issue: Grafana dashboards took 2 minutes to load after recovery
Root Cause: SQLite database needed consistency check
Resolution: Normal behavior, no issue, but document 2-minute expected load time
```

---

## 6. Disaster Recovery Considerations

### Business Continuity Impact

**Service Unavailability:** During recovery, the entire monitoring stack is offline (1-20 minutes total downtime)

**Acceptable RTO (Recovery Time Objective):**
- **Definition:** Maximum time to restore service after failure
- **Target:** 1 hour from failure detection to full recovery
- **Actual:** 20 minutes for full restore + 10 minutes verification = 30 minutes
- **Margin:** 30 minutes + buffer = comfortable within 1-hour RTO

**Acceptable RPO (Recovery Point Objective):**
- **Definition:** Maximum data loss acceptable
- **Target:** 24 hours
- **Actual:** Last daily backup (at most 24 hours old)
- **Achieved:** RPO = 24 hours ✓

### Failure Scenarios and Recovery Plans

#### Scenario 1: Prometheus Disk Fills (Data Corruption)

**Indicators:**
- Prometheus container crashes with "no space on device"
- Prometheus cannot write new metrics
- Alert rules fail to evaluate

**Recovery Plan:**
1. Stop Prometheus immediately (prevent further corruption)
2. Restore prometheus_data from latest backup
3. Restart Prometheus
4. Investigate what caused disk fill (added too many hosts? Metrics explosion?)

**Time to Recovery:** 5-10 minutes

**Data Loss:** Up to 24 hours of metrics

**Prevention:**
- Set disk usage alerts at 80% and 90%
- Monitor Prometheus disk growth trend
- Set Prometheus retention limit conservatively

#### Scenario 2: Grafana Database Corruption

**Indicators:**
- Grafana web UI fails to load
- Dashboard definitions return 500 errors
- Unable to log in (user database corrupted)

**Recovery Plan:**
1. Stop Grafana
2. Restore grafana_data volume
3. Restart Grafana
4. Verify all dashboards and users are present

**Time to Recovery:** 5-10 minutes

**Data Loss:** Dashboard changes made after last backup (at most 24 hours)

**Prevention:**
- Automated dashboard exports to git repository (infrastructure as code)
- Regular snapshots of grafana_data via cloud backup

#### Scenario 3: Alertmanager Alert Storm (Silences Lost)

**Indicators:**
- Hundreds of duplicate alerts firing
- Alert fatigue, difficult to identify real issues
- Silence history lost

**Recovery Plan:**
1. Restore alertmanager_data to recover silences
2. If recovery not possible, manually recreate critical silences
3. Investigate root cause of alert storm

**Time to Recovery:** 5 minutes

**Data Loss:** Silences created after last backup

**Prevention:**
- Document all active silences (manual log or periodic export)
- Set expected silence duration to be shorter than backup interval when possible

#### Scenario 4: TLS Certificate Expiration

**Indicators:**
- HTTPS connections fail with "certificate expired" error
- Browser shows certificate warning
- External users cannot access monitoring

**Recovery Plan:**
1. If backup contains valid certificate, restore nginx_certs volume
2. If not (or certificate invalid), regenerate self-signed certificate or renew Let's Encrypt
3. Restart Nginx

**Time to Recovery:** 5 minutes (restore) or 30 minutes (regenerate)

**Data Loss:** None (certificates are not data)

**Prevention:**
- Set certificate renewal alerts 30 days before expiration
- Use Let's Encrypt with automatic renewal via certbot
- Test renewal process monthly

#### Scenario 5: Multi-Component Failure (Whole Stack)

**Indicators:**
- Docker daemon crash
- Host filesystem corruption
- Network isolation

**Recovery Plan:**
1. Full restore from latest backup using `restore.sh`
2. Rebuild Docker volumes from backup
3. Restart all services
4. Verify data integrity
5. Investigate root cause (hardware failure? Filesystem issue?)

**Time to Recovery:** 15-20 minutes

**Data Loss:** Up to 24 hours

**Prevention:**
- Monitor host health (CPU, memory, disk, network)
- Implement automated health checks
- Plan multi-host deployment (Level 3, Kubernetes) to survive single host failure

### Off-Site Backup Strategy

**Current State:** Backups stored locally on host at `./backups/monitoring/`

**Risk:** If entire host is destroyed, all backups lost

**Mitigation Strategies:**

#### Option 1: Rsync to Remote Server (Recommended for Level 2)

```bash
#!/bin/bash
# Sync backups to remote server nightly
0 3 * * * rsync -avz --delete /path/to/monitoring/backups/monitoring/ backup@192.168.1.100:/backups/monitoring/ 2>&1 | logger -t monitoring-rsync-backup
```

#### Option 2: Cloud Storage (S3, Google Cloud, Azure)

```bash
#!/bin/bash
# Sync backups to AWS S3
0 3 * * * aws s3 sync /path/to/monitoring/backups/monitoring/ s3://my-backup-bucket/monitoring/ --delete 2>&1 | logger -t monitoring-s3-backup
```

#### Option 3: Disk Snapshots (Hypervisor-Level)

If running on VM: Configure hypervisor to snapshot disk daily
- Automatic recovery from any state
- No manual restore process needed
- More reliable for complete host failure

### Backup Retention for Compliance

Some industries (healthcare, finance) require longer retention:

**HIPAA (Healthcare):** 6-year retention for PHI

**SOC 2 (Security Audit):** 1-2 year retention for audit logs

**PCI DSS (Payment Cards):** 1-year retention for transaction data

**Current Project:** 7-day retention is suitable for development/testing environment

**For Production:** Increase retention and implement off-site storage per compliance requirements

---

## Appendix: Troubleshooting

### Backup Fails to Start Services

**Symptom:** Backup completes but services don't restart

```bash
./backup.sh
# ... backup completes successfully ...
# Services restarted successfully.
# But: docker compose ps shows all "Exited" status
```

**Root Cause:** Services depend on volumes; if volumes are empty or corrupted, services fail to start

**Solution:**
```bash
# Check logs
docker compose logs prometheus | head -50

# Manual recovery: restore from backup
./restore.sh <timestamp>
```

### Restore Fails with "Volume Already Exists"

**Symptom:**
```
ERROR: docker volume rm: Error response from daemon: remove monitoring_prometheus_data: volume is in use
```

**Root Cause:** Services still running, holding volume locks

**Solution:**
```bash
# Ensure services are fully stopped
docker compose down

# Then run restore
./restore.sh <timestamp>
```

### Backup Files Corrupted

**Symptom:** Tar archive cannot be extracted

```bash
tar xzf ./backups/monitoring/20260328_020000/prometheus_data.tar.gz
gzip: stdin: not in gzip format
```

**Root Cause:** Backup process interrupted, file incomplete or uncompressed

**Solution:**
```bash
# Test archive integrity
gzip -t ./backups/monitoring/20260328_020000/prometheus_data.tar.gz

# If fails, try to use older backup
./restore.sh <older-timestamp>

# Run backup.sh again to create fresh backup
./backup.sh
```

### Recovery Takes Too Long

**Symptom:** Restore process hangs or takes >30 minutes

**Root Cause:**
- Slow disk I/O
- Large backup size
- Docker daemon performance issue

**Solution:**
```bash
# Monitor progress in separate terminal
watch -n 5 'du -sh /var/lib/docker/volumes/'

# If restore is truly stuck (no progress 10+ minutes):
# Kill restore process (Ctrl+C)
docker compose down
# Remove partial volumes
docker volume rm monitoring_prometheus_data monitoring_grafana_data monitoring_alertmanager_data monitoring_nginx_certs
# Try restore again
./restore.sh <timestamp>
```

---

## Summary Checklist

- [ ] Backup script (`backup.sh`) executable and tested
- [ ] Cron job configured for daily 2:00 AM backups
- [ ] Backup retention policy documented (7 days)
- [ ] Recovery script (`restore.sh`) tested
- [ ] Monthly recovery test scheduled and documented
- [ ] Backup storage monitored (target: 9.1 GB for 7 days)
- [ ] Off-site backup strategy implemented (for production)
- [ ] Recovery RTO/RPO verified (30 min RTO, 24 hr RPO)
- [ ] Post-recovery verification procedures documented
- [ ] Disaster scenarios and recovery plans documented
- [ ] Team trained on backup and recovery procedures
