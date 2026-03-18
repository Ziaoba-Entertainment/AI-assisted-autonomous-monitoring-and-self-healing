#!/bin/bash
# /opt/ziaoba-monitor/install.sh
# Master Install, Update and Maintenance Script for Ziaoba Monitoring Stack
# Version: 1.0.0

set -euo pipefail

ZIAOBA_MONITOR_VERSION='1.0.1'
# Use realpath to resolve symlinks and ensure we compare physical paths
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
TARGET_DIR="/opt/ziaoba-monitor"
LOG_FILE="$TARGET_DIR/install.log"

# Ensure target directory exists for logging
mkdir -p "$TARGET_DIR"
touch "$LOG_FILE"
chmod 644 "$LOG_FILE"

# Colour Output Helpers
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info() { echo -e "${CYAN}[INFO]${NC} $1" | tee -a "$LOG_FILE"; }
log_ok() { echo -e "${GREEN}[OK]${NC} $1" | tee -a "$LOG_FILE"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1" | tee -a "$LOG_FILE"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" | tee -a "$LOG_FILE"; }

# Flags
DRY_RUN=0
YES_FLAG=0

# Parse arguments
COMMAND=${1:-"help"}
shift || true

while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run) DRY_RUN=1; shift ;;
        --yes) YES_FLAG=1; shift ;;
        *) shift ;;
    esac
done

# Helper: Confirmation
confirm() {
    if [[ $YES_FLAG -eq 1 ]]; then return 0; fi
    read -p "$1 [y/N]: " response
    [[ "$response" =~ ^([yY][eE][sS]|[yY])$ ]]
}

# --- COMMANDS ---

cmd_help() {
    echo "Usage: sudo ./install.sh [command] [--dry-run] [--yes]"
    echo ""
    echo "Commands:"
    echo "  install   - Full fresh installation"
    echo "  update    - Pull config changes and restart affected services"
    echo "  upgrade   - Upgrade package versions with confirmation"
    echo "  status    - Show all monitoring service statuses"
    echo "  start     - Start all monitoring services"
    echo "  stop      - Stop all monitoring services"
    echo "  restart   - Restart all monitoring services"
    echo "  logs      - Tail all monitoring logs"
    echo "  backup    - Backup configs to /opt/ziaoba-monitor/backups/"
    echo "  restore   - Restore from backup"
    echo "  test      - Run full health check suite"
    echo "  uninstall - Remove monitoring stack"
    echo "  help      - Print this help"
}

check_preflight() {
    log_info "Running pre-flight checks..."
    local failed=0

    [[ $EUID -ne 0 ]] && log_error "Must run as root" && failed=1
    
    if [[ $(lsb_release -cs) != "noble" ]]; then
        log_error "OS must be Ubuntu 24.04 (noble)"
        failed=1
    else
        log_ok "OS: Ubuntu 24.04 (noble)"
    fi

    if [[ ! -d "/opt/transcoder/" ]]; then
        log_error "/opt/transcoder/ not found. Transcoder must be installed first."
        failed=1
    else
        log_ok "Transcoder found"
    fi

    if [[ ! -d "/opt/adserver/" ]]; then
        log_error "/opt/adserver/ not found. Ad server must be installed first."
        failed=1
    else
        log_ok "Ad server found"
    fi

    if ! apt-get update -qq; then
        log_error "Internet connectivity check failed (apt-get update)"
        failed=1
    else
        log_ok "Internet connectivity OK"
    fi

    # Compare physical paths to avoid symlink loops
    local physical_target=$(mkdir -p "$TARGET_DIR" && cd "$TARGET_DIR" && pwd -P)
    if [[ "$SCRIPT_DIR" != "$physical_target" ]]; then
        log_warn "Script is not running from $TARGET_DIR. Current: $SCRIPT_DIR"
        log_info "The installer will automatically sync files to $TARGET_DIR."
    else
        log_ok "Running from target directory $TARGET_DIR"
    fi

    if [[ $failed -eq 1 ]]; then
        log_error "Pre-flight checks failed. Aborting."
        exit 1
    fi
}

setup_user() {
    log_info "Setting up monitoring user and group..."
    getent group monitoring || groupadd monitoring
    id -u monitoring &>/dev/null || useradd -r -g monitoring -s /bin/false monitoring
    usermod -aG monitoring monitoring
    
    # Ensure loki and prometheus users/groups exist if packages didn't create them
    getent group prometheus || groupadd prometheus || true
    id -u prometheus &>/dev/null || useradd -r -g prometheus -s /bin/false prometheus || true
    
    getent group loki || groupadd loki || true
    id -u loki &>/dev/null || useradd -r -g loki -s /bin/false loki || true
    
    log_ok "Users and groups configured"
}

setup_credentials() {
    log_info "Setting up credentials in /etc/ziaoba/..."
    mkdir -p /etc/ziaoba/
    chown root:monitoring /etc/ziaoba/
    chmod 750 /etc/ziaoba/

    # Redis
    if [[ -f /etc/ziaoba/redis.env ]]; then
        log_info "Redis credentials already configured"
    else
        read -p "Enter Redis password (from /etc/redis/redis.conf): " redis_pass
        cat <<EOF > /etc/ziaoba/redis.env
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_PASSWORD=$redis_pass
EOF
        chmod 640 /etc/ziaoba/redis.env
        chown root:monitoring /etc/ziaoba/redis.env
        log_ok "Redis credentials saved"
    fi

    # Gemini
    if [[ -f /etc/ziaoba/gemini.env ]]; then
        log_info "Gemini credentials already configured"
    else
        log_info "Get your Gemini API key at: https://aistudio.google.com/apikey"
        read -p "Enter Gemini API key: " gemini_key
        echo "GEMINI_API_KEY=$gemini_key" > /etc/ziaoba/gemini.env
        chmod 640 /etc/ziaoba/gemini.env
        chown root:monitoring /etc/ziaoba/gemini.env
        log_ok "Gemini credentials saved"
    fi

    # GitHub
    if [[ -f /etc/ziaoba/github.env ]]; then
        log_info "GitHub credentials already configured"
    else
        log_info "Create a PAT at: https://github.com/settings/tokens"
        log_info "Required scopes: repo (full), pull_requests:write"
        read -p "Enter GitHub Personal Access Token: " github_pat
        cat <<EOF > /etc/ziaoba/github.env
GITHUB_PAT=$github_pat
GITHUB_ORG=Ziaoba-Entertainment
GITHUB_TRANSCODER_REPO=Transcoding-Server---Ubuntu-server-24.04-LTS
GITHUB_ADSERVER_REPO=HLS-Ad-Server-Ubuntu-24.04-LTS
EOF
        chmod 640 /etc/ziaoba/github.env
        chown root:monitoring /etc/ziaoba/github.env
        log_ok "GitHub credentials saved"
    fi
}

install_packages() {
    log_info "Installing system packages..."
    apt-get update -qq
    apt-get install -y curl wget git unzip jq sqlite3 python3-pip python3-venv tmux bc rsync

    # Add Repos
    if [[ ! -f /etc/apt/sources.list.d/grafana.list ]]; then
        log_info "Adding Grafana repository..."
        mkdir -p /etc/apt/keyrings/
        wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor | tee /etc/apt/keyrings/grafana.gpg > /dev/null
        echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" | tee /etc/apt/sources.list.d/grafana.list
    fi

    apt-get update -qq
    apt-get install -y prometheus prometheus-node-exporter prometheus-alertmanager
    apt-get install -y grafana
    apt-get install -y loki promtail
    apt-get install -y prometheus-blackbox-exporter
    apt-get install -y prometheus-redis-exporter
    apt-get install -y prometheus-nginx-exporter

    # Record versions
    {
        echo "Ziaoba Monitor: $ZIAOBA_MONITOR_VERSION"
        prometheus --version | head -n 1
        grafana-server -v
        loki --version | head -n 1
    } > /opt/ziaoba-monitor/versions.txt
    log_ok "Packages installed"
}

setup_venv() {
    log_info "Setting up Python virtual environment..."
    python3 -m venv /opt/ziaoba-monitor/venv/
    /opt/ziaoba-monitor/venv/bin/pip install --upgrade pip -q
    /opt/ziaoba-monitor/venv/bin/pip install -q \
        fastapi uvicorn google-generativeai prometheus_client \
        redis python-dotenv structlog requests aiofiles \
        pytest flake8 httpx aiosqlite
    log_ok "Python venv ready"
}

deploy_file() {
    local src=$1
    local dst=$2
    local src_trimmed="${src%/}"
    local dst_trimmed="${dst%/}"
    local src_is_dir=0
    
    if [[ ! -f "$src_trimmed" && ! -d "$src_trimmed" ]]; then
        log_warn "Source $src does not exist, skipping"
        return
    fi

    [[ -d "$src_trimmed" ]] && src_is_dir=1

    # Resolve to absolute paths to compare
    local abs_src=$(cd "$(dirname "$src_trimmed")" && pwd)/$(basename "$src_trimmed")
    local abs_dst=$(mkdir -p "$(dirname "$dst_trimmed")" && cd "$(dirname "$dst_trimmed")" && pwd)/$(basename "$dst_trimmed")

    if [[ "$abs_src" == "$abs_dst" ]]; then
        return
    fi

    if [[ -e "$dst_trimmed" ]]; then
        cp -a "$dst_trimmed" "${dst_trimmed}.bak.$(date +%Y%m%d%H%M%S)"
    fi
    mkdir -p "$(dirname "$dst_trimmed")"

    if [[ $src_is_dir -eq 1 ]]; then
        mkdir -p "$dst_trimmed"
        cp -a "${src_trimmed}/." "$dst_trimmed/"
    else
        cp -a "$src_trimmed" "$dst_trimmed"
    fi

    log_ok "Deployed: $dst_trimmed"
}

deploy_configs() {
    log_info "Deploying configuration files..."
    deploy_file "$SCRIPT_DIR/configs/prometheus.yml" "/etc/prometheus/prometheus.yml"
    deploy_file "$SCRIPT_DIR/configs/alert_rules.yml" "/etc/prometheus/alert_rules.yml"
    deploy_file "$SCRIPT_DIR/configs/alertmanager.yml" "/etc/prometheus/alertmanager.yml"
    deploy_file "$SCRIPT_DIR/configs/loki-config.yml" "/etc/loki/loki-config.yml"
    deploy_file "$SCRIPT_DIR/configs/promtail-config.yml" "/etc/promtail/promtail-config.yml"
    
    deploy_file "$SCRIPT_DIR/grafana/grafana.ini" "/etc/grafana/grafana.ini"
    deploy_file "$SCRIPT_DIR/grafana/provisioning/" "/etc/grafana/provisioning/"
    deploy_file "$SCRIPT_DIR/grafana/dashboards/" "/opt/ziaoba-monitor/grafana/dashboards/"
    deploy_file "$SCRIPT_DIR/loki-rules/" "/opt/ziaoba-monitor/loki-rules/"
}

set_permissions() {
    log_info "Setting file permissions..."
    chmod +x /opt/ziaoba-monitor/playbooks/*.sh || true
    chown -R monitoring:monitoring /opt/ziaoba-monitor/agent/
    chown -R monitoring:monitoring /opt/ziaoba-monitor/exporters/ || true
    chown -R monitoring:monitoring /opt/ziaoba-monitor/scripts/ || true
    mkdir -p /opt/ziaoba-monitor/playbooks/logs/
    mkdir -p /opt/ziaoba-monitor/agent/logs/
    chown -R monitoring:monitoring /opt/ziaoba-monitor/playbooks/logs/
    chown -R monitoring:monitoring /opt/ziaoba-monitor/agent/logs/
    
    # Ensure adserver directory and db are accessible
    mkdir -p /opt/adserver/
    if [[ ! -f /opt/adserver/adserver.db ]]; then
        touch /opt/adserver/adserver.db
        sqlite3 /opt/adserver/adserver.db "CREATE TABLE IF NOT EXISTS ads (id INTEGER PRIMARY KEY, name TEXT, active INTEGER);"
        sqlite3 /opt/adserver/adserver.db "CREATE TABLE IF NOT EXISTS impressions (id INTEGER PRIMARY KEY, ad_id INTEGER, played_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP);"
        sqlite3 /opt/adserver/adserver.db "INSERT INTO ads (name, active) VALUES ('Default Ad', 1);"
    fi
    chmod 777 /opt/adserver/
    chmod 666 /opt/adserver/adserver.db
    
    # Ensure prometheus and loki data directories exist and are owned by the correct users
    mkdir -p /var/lib/prometheus/
    chown -R prometheus:prometheus /var/lib/prometheus/ || chown -R monitoring:monitoring /var/lib/prometheus/ || true
    
    mkdir -p /var/lib/loki/
    chown -R loki:loki /var/lib/loki/ || chown -R monitoring:monitoring /var/lib/loki/ || true
    
    mkdir -p /opt/ziaoba-monitor/loki/
    chown -R loki:loki /opt/ziaoba-monitor/loki/ || chown -R monitoring:monitoring /opt/ziaoba-monitor/loki/ || true
    
    # Ensure config files are readable by the services
    chown -R root:prometheus /etc/prometheus/ || true
    chmod 755 /etc/prometheus/ || true
    chmod 644 /etc/prometheus/*.yml || true
    
    # Grafana permissions
    mkdir -p /etc/grafana/
    chown -R root:grafana /etc/grafana/ || true
    chmod 755 /etc/grafana/ || true
    chmod 644 /etc/grafana/grafana.ini || true
    
    # Add monitoring user to prometheus and loki groups for management
    usermod -aG prometheus monitoring || true
    usermod -aG loki monitoring || true
    
    log_ok "Permissions set"
}

install_services() {
    log_info "Installing systemd services..."
    cp "$SCRIPT_DIR/ziaoba-exporter.service" "/etc/systemd/system/" || log_warn "ziaoba-exporter.service missing"
    cp "$SCRIPT_DIR/ziaoba-ai-agent.service" "/etc/systemd/system/" || log_warn "ziaoba-ai-agent.service missing"
    cp "$SCRIPT_DIR/ziaoba-log-analyser.service" "/etc/systemd/system/" || log_warn "ziaoba-log-analyser.service missing"
    
    systemctl daemon-reload
    systemctl enable prometheus prometheus-alertmanager grafana-server loki promtail prometheus-blackbox-exporter prometheus-node-exporter prometheus-redis-exporter prometheus-nginx-exporter
    systemctl enable ziaoba-exporter ziaoba-ai-agent ziaoba-log-analyser || true
    log_ok "Services enabled"
}

verify_service_started() {
    local name=$1
    log_info "Starting $name..."
    systemctl start "$name"
    sleep 3
    if systemctl is-active "$name" >/dev/null; then
        log_ok "$name is running"
    else
        log_error "$name failed to start"
        exit 1
    fi
}

start_stack() {
    log_info "Starting monitoring stack in dependency order..."
    verify_service_started prometheus
    verify_service_started prometheus-alertmanager
    verify_service_started loki
    verify_service_started promtail
    verify_service_started prometheus-blackbox-exporter
    verify_service_started prometheus-node-exporter
    verify_service_started prometheus-redis-exporter
    verify_service_started prometheus-nginx-exporter
    verify_service_started grafana-server
    verify_service_started ziaoba-exporter
    verify_service_started ziaoba-log-analyser
    verify_service_started ziaoba-ai-agent
}

check_health() {
    # Restart services to apply changes
    systemctl daemon-reload
    systemctl restart prometheus grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent
    
    log_info "Running health check suite..."
    local failed=0

    check_item() {
        local name=$1
        local cmd=$2
        if eval "$cmd" >/dev/null 2>&1; then
            echo -e "  [${GREEN}PASS${NC}] $name"
        else
            echo -e "  [${RED}FAIL${NC}] $name"
            failed=1
        fi
    }

    check_item "Prometheus" "curl -sf http://127.0.0.1:9090/-/healthy"
    check_item "Alertmanager" "curl -sf http://127.0.0.1:9093/-/healthy"
    check_item "Grafana" "curl -sf http://127.0.0.1:3005/api/health"
    check_item "Loki" "curl -sf http://127.0.0.1:3100/ready"
    check_item "Exporter" "curl -sf http://127.0.0.1:9200/metrics | grep -q ziaoba_"
    check_item "AI Agent" "curl -sf http://127.0.0.1:9300/health"
    check_item "Redis" "source /etc/ziaoba/redis.env && redis-cli -h 127.0.0.1 -a \$REDIS_PASSWORD ping"
    check_item "SQLite ads DB" "sqlite3 /opt/adserver/adserver.db 'SELECT count(*) FROM ads'"
    check_item "Ad server" "curl -sf http://127.0.0.1:8083/health"
    check_item "Transcoder UI" "curl -sf http://127.0.0.1:6666/api/queue/status"
    
    # Windows exporter (WARN only)
    if curl -sf --connect-timeout 5 http://192.168.0.105:9182/metrics >/dev/null 2>&1; then
        echo -e "  [${GREEN}PASS${NC}] Win exporter"
    else
        echo -e "  [${YELLOW}WARN${NC}] Win exporter (unreachable)"
    fi

    return $failed
}

validate_configs() {
    log_info "Validating configuration files..."
    local cfg
    for cfg in /etc/prometheus/prometheus.yml /etc/prometheus/alert_rules.yml /etc/prometheus/alertmanager.yml /etc/loki/loki-config.yml /etc/promtail/promtail-config.yml; do
        if [[ ! -s "$cfg" ]]; then
            log_error "Missing or empty config: $cfg"
            return 1
        fi
    done

    if command -v promtool >/dev/null 2>&1; then
        promtool check config /etc/prometheus/prometheus.yml >/dev/null
        promtool check rules /etc/prometheus/alert_rules.yml >/dev/null
    else
        log_warn "promtool not available; skipped deep Prometheus lint checks"
    fi

    log_ok "Configuration validation passed"
}

print_summary() {
    echo -e "\n${CYAN}==================================================${NC}"
    echo -e "${GREEN}Ziaoba Monitoring Stack Installation Complete!${NC}"
    echo -e "${CYAN}==================================================${NC}"
    echo -e "Access URLs:"
    echo -e "  Grafana:      http://192.168.0.103:3000  (admin / admin)"
    echo -e "  Prometheus:   http://192.168.0.103:9090"
    echo -e "  Alertmanager: http://192.168.0.103:9093"
    echo -e "  AI Agent:     http://192.168.0.103:9300"
    echo -e "  Loki:         http://192.168.0.103:3100"
    echo -e "\nNext Steps:"
    echo -e "  1. Change Grafana admin password immediately"
    echo -e "  2. Verify Redis credentials: sudo ./install.sh test"
    echo -e "  3. Enable MikroTik SNMP and update /etc/prometheus/prometheus.yml"
    echo -e "  4. Add Cloudflare API token to agent config"
    echo -e "  5. Set branch protection on both GitHub repos"
    echo -e "  6. Set DRY_RUN=1 in ziaoba-ai-agent.service for first 48 hours"
    echo -e "${CYAN}==================================================${NC}\n"
}

# --- COMMAND IMPLEMENTATIONS ---

sync_source() {
    local physical_target=$(mkdir -p "$TARGET_DIR" && cd "$TARGET_DIR" && pwd -P)
    if [[ "$SCRIPT_DIR" == "$physical_target" ]]; then
        return
    fi

    # Prevent infinite loops if sync fails to change the path
    if [[ "${ZIAOBA_SYNCED:-0}" == "1" ]]; then
        log_error "Sync loop detected. Script is still running from $SCRIPT_DIR instead of $TARGET_DIR."
        exit 1
    fi

    log_info "Syncing source files to $TARGET_DIR..."
    mkdir -p "$TARGET_DIR"
    
    # Use rsync if available, else fallback to cp
    if command -v rsync &>/dev/null; then
        rsync -a "$SCRIPT_DIR/" "$TARGET_DIR/" --exclude .git --exclude backups --exclude venv --exclude "*.log"
    else
        # Ensure target subdirectories exist for cp fallback
        mkdir -p "$TARGET_DIR/agent" "$TARGET_DIR/configs" "$TARGET_DIR/exporters" "$TARGET_DIR/playbooks" "$TARGET_DIR/scripts" "$TARGET_DIR/grafana"
        cp -rf "$SCRIPT_DIR"/* "$TARGET_DIR/" 2>/dev/null || true
    fi
    
    log_ok "Source synced to $TARGET_DIR"
    chmod +x "$TARGET_DIR/install.sh"
    log_info "Restarting installer from target directory..."
    
    # Re-execute the script from the new location to ensure consistency
    local args=()
    [[ $DRY_RUN -eq 1 ]] && args+=("--dry-run")
    [[ $YES_FLAG -eq 1 ]] && args+=("--yes")
    
    export ZIAOBA_SYNCED=1
    exec "$TARGET_DIR/install.sh" "$COMMAND" "${args[@]}"
}

cmd_install() {
    log_info "=== STARTING FULL INSTALLATION ==="
    check_preflight
    
    log_info "STEP 1: Syncing Source"
    sync_source
    
    log_info "STEP 2: System User Setup"
    setup_user
    
    log_info "STEP 3: Credential Configuration (INTERACTIVE)"
    setup_credentials
    
    log_info "STEP 4: System Package Installation (Apt)"
    install_packages
    
    log_info "STEP 5: Python Virtual Environment Setup"
    setup_venv
    
    log_info "STEP 6: Deploying Configuration Files"
    deploy_configs
    
    log_info "STEP 7: Setting Permissions"
    set_permissions
    
    log_info "STEP 8: Installing Systemd Services"
    install_services
    
    log_info "STEP 9: Starting Services"
    start_stack
    
    log_info "STEP 10: Final Health Verification"
    check_health || log_warn "Some health checks failed"
    
    print_summary
}

cmd_backup() {
    log_info "Creating backup..."
    local BACKUP_DIR=/opt/ziaoba-monitor/backups
    mkdir -p "$BACKUP_DIR"
    local TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    tar -czf "$BACKUP_DIR/backup_$TIMESTAMP.tar.gz" \
        /etc/prometheus/ /etc/loki/ /etc/promtail/ \
        /opt/ziaoba-monitor/grafana/ \
        /opt/ziaoba-monitor/configs/ \
        /opt/ziaoba-monitor/loki-rules/ 2>/dev/null || true
    
    # Keep only last 5
    ls -t "$BACKUP_DIR"/backup_*.tar.gz | tail -n +6 | xargs rm -f 2>/dev/null || true
    log_ok "Backup created: $BACKUP_DIR/backup_$TIMESTAMP.tar.gz"
}

cmd_upgrade() {
    log_info "Upgrading monitoring stack..."
    cat /opt/ziaoba-monitor/versions.txt || true
    
    if confirm "Proceed with package upgrades?"; then
        cmd_backup
        apt-get install --only-upgrade prometheus grafana loki promtail prometheus-alertmanager
        /opt/ziaoba-monitor/venv/bin/pip install --upgrade fastapi uvicorn google-generativeai prometheus_client redis python-dotenv structlog requests aiofiles pytest flake8 httpx aiosqlite
        
        # Update versions.txt
        {
            echo "Ziaoba Monitor: $ZIAOBA_MONITOR_VERSION"
            prometheus --version | head -n 1
            grafana-server -v
            loki --version | head -n 1
        } > /opt/ziaoba-monitor/versions.txt
        
        check_health
    fi
}

cmd_uninstall() {
    log_warn "This will REMOVE all monitoring services and configs."
    if confirm "Are you absolutely sure?" && confirm "Final confirmation: DELETE EVERYTHING?"; then
        cmd_backup
        systemctl stop prometheus prometheus-alertmanager grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent ziaoba-log-analyser || true
        systemctl disable prometheus prometheus-alertmanager grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent ziaoba-log-analyser || true
        
        apt-get remove -y prometheus grafana loki promtail prometheus-alertmanager
        rm -rf /opt/ziaoba-monitor/venv/
        log_ok "Monitoring stack removed. Configs preserved in /opt/ziaoba-monitor/ and /etc/"
    fi
}

cmd_logs() {
    if command -v tmux &>/dev/null; then
        tmux new-session -s ziaoba-logs -d
        tmux send-keys -t ziaoba-logs "journalctl -fu ziaoba-ai-agent" C-m
        tmux split-window -h -t ziaoba-logs "journalctl -fu ziaoba-exporter"
        tmux split-window -v -t ziaoba-logs "tail -f /opt/adserver/adserver.log"
        tmux select-pane -t 0
        tmux split-window -v -t ziaoba-logs "tail -f /var/log/transcoder/worker.log"
        tmux attach-session -t ziaoba-logs
    else
        journalctl -fu ziaoba-ai-agent -fu ziaoba-exporter -fu ziaoba-log-analyser -fu prometheus -fu grafana-server
    fi
}

# Main Dispatcher
case "$COMMAND" in
    install)   cmd_install ;;
    update)    deploy_configs; set_permissions; validate_configs; systemctl restart prometheus grafana-server loki promtail ziaoba-ai-agent ;;
    upgrade)   cmd_upgrade ;;
    status)    systemctl status prometheus prometheus-alertmanager grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent ;;
    start)     start_stack ;;
    stop)      systemctl stop prometheus prometheus-alertmanager grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent ziaoba-log-analyser ;;
    restart)   systemctl restart prometheus prometheus-alertmanager grafana-server loki promtail ziaoba-exporter ziaoba-ai-agent ziaoba-log-analyser ;;
    logs)      cmd_logs ;;
    backup)    cmd_backup ;;
    test)      check_health ;;
    uninstall) cmd_uninstall ;;
    help)      cmd_help ;;
    *)         log_error "Unknown command: $COMMAND"; cmd_help; exit 1 ;;
esac
