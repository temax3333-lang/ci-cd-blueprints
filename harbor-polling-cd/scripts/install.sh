#!/bin/bash

# Harbor Polling CD - Generic Installer
# Works for any bank/environment

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default values
BANK_NAME=""
HARBOR_URL=""
HARBOR_USERNAME=""
HARBOR_PASSWORD=""
INSTALL_DIR="/home/user/harbor-webhook"
SERVICE_NAME="harbor-polling-cd"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --bank)
            BANK_NAME="$2"
            shift 2
            ;;
        --harbor-url)
            HARBOR_URL="$2"
            shift 2
            ;;
        --username)
            HARBOR_USERNAME="$2"
            shift 2
            ;;
        --password)
            HARBOR_PASSWORD="$2"
            shift 2
            ;;
        --install-dir)
            INSTALL_DIR="$2"
            shift 2
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --bank NAME          Bank/organization name (e.g., acme, acme)"
            echo "  --harbor-url URL     Harbor registry URL (e.g., https://harbor.bank.com)"
            echo "  --username USER      Harbor username"
            echo "  --password PASS      Harbor password"
            echo "  --install-dir DIR    Installation directory (default: /home/user/harbor-webhook)"
            echo "  --help               Show this help message"
            echo ""
            echo "Example:"
            echo "  $0 --bank acme --harbor-url https://harbor.example.com --username admin --password <password>"
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Validate required arguments
if [ -z "$BANK_NAME" ]; then
    echo -e "${RED}Error: --bank is required${NC}"
    echo "Use --help for usage information"
    exit 1
fi

if [ -z "$HARBOR_URL" ]; then
    echo -e "${RED}Error: --harbor-url is required${NC}"
    echo "Use --help for usage information"
    exit 1
fi

if [ -z "$HARBOR_USERNAME" ]; then
    echo -e "${RED}Error: --username is required${NC}"
    echo "Use --help for usage information"
    exit 1
fi

if [ -z "$HARBOR_PASSWORD" ]; then
    echo -e "${RED}Error: --password is required${NC}"
    echo "Use --help for usage information"
    exit 1
fi

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Harbor Polling CD Installer${NC}"
echo -e "${GREEN}========================================${NC}"
echo -e "Bank: ${YELLOW}$BANK_NAME${NC}"
echo -e "Harbor URL: ${YELLOW}$HARBOR_URL${NC}"
echo -e "Username: ${YELLOW}$HARBOR_USERNAME${NC}"
echo -e "Install Dir: ${YELLOW}$INSTALL_DIR${NC}"
echo ""

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo -e "${YELLOW}Warning: Not running as root. Some operations may fail.${NC}"
    echo -e "${YELLOW}Consider running with sudo for system-wide installation.${NC}"
    echo ""
fi

# Create installation directory
echo -e "${GREEN}[1/7] Creating installation directory...${NC}"
mkdir -p "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR/backups"

echo -e "${GREEN}[2/7] Copying script files...${NC}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cp "$SCRIPT_DIR/scripts/harbor-polling-cd.py" "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR/harbor-polling-cd.py"

# Create config.json from template
echo -e "${GREEN}[3/7] Creating configuration file...${NC}"
cat > "$INSTALL_DIR/config.json" <<EOF
{
  "harbor": {
    "url": "$HARBOR_URL",
    "username": "$HARBOR_USERNAME",
    "password": "$HARBOR_PASSWORD"
  },
  "paths": {
    "backup_dir": "$INSTALL_DIR/backups",
    "state_file": "$INSTALL_DIR/failed-tags.json",
    "pause_file": "$INSTALL_DIR/paused-services.json",
    "log_file": "/var/log/harbor-polling-cd.log",
    "script_dir": "$INSTALL_DIR"
  },
  "settings": {
    "poll_interval": 60,
    "health_check_timeout": 300,
    "tag_pattern": "^v?\\d+\\.\\d+\\.\\d+(-[a-zA-Z0-9._-]+)?$"
  },
  "deployments": {}
}
EOF

chmod 600 "$INSTALL_DIR/config.json"
echo -e "${GREEN}Config file created: $INSTALL_DIR/config.json${NC}"
echo -e "${YELLOW}Please edit config.json to add your deployments${NC}"

# Install Python dependencies
echo -e "${GREEN}[4/7] Installing Python dependencies...${NC}"
if command -v pip3 &> /dev/null; then
    pip3 install packaging
else
    echo -e "${RED}Error: pip3 not found. Please install Python3 and pip3 first.${NC}"
    exit 1
fi

# Create systemd service
echo -e "${GREEN}[5/7] Creating systemd service...${NC}"
cat > "/etc/systemd/system/$SERVICE_NAME.service" <<EOF
[Unit]
Description=Harbor Polling CD Service ($BANK_NAME)
After=network.target

[Service]
Type=simple
User=root
Environment=KUBECONFIG=/root/.kube/config
ExecStart=/usr/bin/python3 $INSTALL_DIR/harbor-polling-cd.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

# Reload systemd
echo -e "${GREEN}[6/7] Reloading systemd...${NC}"
systemctl daemon-reload

# Enable service (but don't start yet - need config first)
echo -e "${GREEN}[7/7] Enabling service...${NC}"
systemctl enable "$SERVICE_NAME"

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Installation Complete!${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo -e "${YELLOW}Next Steps:${NC}"
echo "1. Edit configuration file:"
echo "   nano $INSTALL_DIR/config.json"
echo ""
echo "2. Add your deployments to the 'deployments' section"
echo ""
echo "3. Validate configuration:"
echo "   $SCRIPT_DIR/validate-config.sh $INSTALL_DIR/config.json"
echo ""
echo "4. Start the service:"
echo "   sudo systemctl start $SERVICE_NAME"
echo ""
echo "5. Check status:"
echo "   sudo systemctl status $SERVICE_NAME"
echo ""
echo "6. View logs:"
echo "   tail -f /var/log/harbor-polling-cd.log"
echo ""
echo -e "${GREEN}Installation directory: $INSTALL_DIR${NC}"
echo -e "${GREEN}Service name: $SERVICE_NAME${NC}"
echo ""
