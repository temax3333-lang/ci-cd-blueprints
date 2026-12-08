#!/bin/bash

# Harbor Polling CD - Configuration Validator
# Validates config.json before deployment

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default config file
CONFIG_FILE="${1:-config.json}"

# Check if config file exists
if [ ! -f "$CONFIG_FILE" ]; then
    echo -e "${RED}Error: Config file not found: $CONFIG_FILE${NC}"
    exit 1
fi

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Harbor Polling CD - Config Validator${NC}"
echo -e "${GREEN}========================================${NC}"
echo -e "Config file: ${YELLOW}$CONFIG_FILE${NC}"
echo ""

# Validate JSON syntax
echo -e "${GREEN}[1/8] Checking JSON syntax...${NC}"
if python3 -m json.tool "$CONFIG_FILE" > /dev/null 2>&1; then
    echo -e "${GREEN}✓ JSON syntax is valid${NC}"
else
    echo -e "${RED}✗ JSON syntax is invalid${NC}"
    exit 1
fi

# Check required sections
echo -e "${GREEN}[2/8] Checking required sections...${NC}"

# Check harbor section
if python3 -c "import json; c=json.load(open('$CONFIG_FILE')); assert 'harbor' in c" 2>/dev/null; then
    echo -e "${GREEN}✓ Harbor section found${NC}"
else
    echo -e "${RED}✗ Harbor section missing${NC}"
    exit 1
fi

# Check paths section
if python3 -c "import json; c=json.load(open('$CONFIG_FILE')); assert 'paths' in c" 2>/dev/null; then
    echo -e "${GREEN}✓ Paths section found${NC}"
else
    echo -e "${RED}✗ Paths section missing${NC}"
    exit 1
fi

# Check settings section
if python3 -c "import json; c=json.load(open('$CONFIG_FILE')); assert 'settings' in c" 2>/dev/null; then
    echo -e "${GREEN}✓ Settings section found${NC}"
else
    echo -e "${RED}✗ Settings section missing${NC}"
    exit 1
fi

# Check deployments section
if python3 -c "import json; c=json.load(open('$CONFIG_FILE')); assert 'deployments' in c" 2>/dev/null; then
    echo -e "${GREEN}✓ Deployments section found${NC}"
else
    echo -e "${RED}✗ Deployments section missing${NC}"
    exit 1
fi

# Validate harbor credentials
echo -e "${GREEN}[3/8] Validating Harbor configuration...${NC}"
HARBOR_URL=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['harbor']['url'])")
HARBOR_USERNAME=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['harbor']['username'])")
HARBOR_PASSWORD=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['harbor']['password'])")

if [ "$HARBOR_URL" = "YOUR_HARBOR_URL" ] || [ -z "$HARBOR_URL" ]; then
    echo -e "${RED}✗ Harbor URL not configured${NC}"
    exit 1
else
    echo -e "${GREEN}✓ Harbor URL: $HARBOR_URL${NC}"
fi

if [ "$HARBOR_USERNAME" = "YOUR_USERNAME" ] || [ -z "$HARBOR_USERNAME" ]; then
    echo -e "${RED}✗ Harbor username not configured${NC}"
    exit 1
else
    echo -e "${GREEN}✓ Harbor username: $HARBOR_USERNAME${NC}"
fi

if [ "$HARBOR_PASSWORD" = "YOUR_PASSWORD" ] || [ -z "$HARBOR_PASSWORD" ]; then
    echo -e "${RED}✗ Harbor password not configured${NC}"
    exit 1
else
    echo -e "${GREEN}✓ Harbor password: [REDACTED]${NC}"
fi

# Validate paths
echo -e "${GREEN}[4/8] Validating paths...${NC}"
BACKUP_DIR=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['paths']['backup_dir'])")
STATE_FILE=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['paths']['state_file'])")
PAUSE_FILE=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['paths']['pause_file'])")
LOG_FILE=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['paths']['log_file'])")

# Check if directories can be created
if mkdir -p "$BACKUP_DIR" 2>/dev/null; then
    echo -e "${GREEN}✓ Backup directory: $BACKUP_DIR${NC}"
else
    echo -e "${RED}✗ Cannot create backup directory: $BACKUP_DIR${NC}"
    exit 1
fi

# Check if log file directory exists
LOG_DIR=$(dirname "$LOG_FILE")
if [ -d "$LOG_DIR" ] || mkdir -p "$LOG_DIR" 2>/dev/null; then
    echo -e "${GREEN}✓ Log directory: $LOG_DIR${NC}"
else
    echo -e "${RED}✗ Cannot create log directory: $LOG_DIR${NC}"
    exit 1
fi

# Validate settings
echo -e "${GREEN}[5/8] Validating settings...${NC}"
POLL_INTERVAL=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['settings']['poll_interval'])")
HEALTH_CHECK_TIMEOUT=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['settings']['health_check_timeout'])")
TAG_PATTERN=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['settings']['tag_pattern'])")

if [ "$POLL_INTERVAL" -gt 0 ] 2>/dev/null; then
    echo -e "${GREEN}✓ Poll interval: ${POLL_INTERVAL}s${NC}"
else
    echo -e "${RED}✗ Invalid poll interval: $POLL_INTERVAL${NC}"
    exit 1
fi

if [ "$HEALTH_CHECK_TIMEOUT" -gt 0 ] 2>/dev/null; then
    echo -e "${GREEN}✓ Health check timeout: ${HEALTH_CHECK_TIMEOUT}s${NC}"
else
    echo -e "${RED}✗ Invalid health check timeout: $HEALTH_CHECK_TIMEOUT${NC}"
    exit 1
fi

if [ -n "$TAG_PATTERN" ]; then
    echo -e "${GREEN}✓ Tag pattern: $TAG_PATTERN${NC}"
else
    echo -e "${RED}✗ Tag pattern not configured${NC}"
    exit 1
fi

# Validate deployments
echo -e "${GREEN}[6/8] Validating deployments...${NC}"
DEPLOYMENT_COUNT=$(python3 -c "import json; print(len(json.load(open('$CONFIG_FILE'))['deployments']))")

if [ "$DEPLOYMENT_COUNT" -eq 0 ]; then
    echo -e "${YELLOW}⚠ No deployments configured${NC}"
    echo -e "${YELLOW}  Add deployments to the 'deployments' section before starting${NC}"
else
    echo -e "${GREEN}✓ Found $DEPLOYMENT_COUNT deployment(s)${NC}"
    
    # Validate each deployment
    python3 << EOF
import json
import sys

with open('$CONFIG_FILE') as f:
    config = json.load(f)

errors = []
for repo, deploy in config['deployments'].items():
    # Check required fields
    required = ['namespace', 'deployment', 'container']
    for field in required:
        if field not in deploy:
            errors.append(f"{repo}: Missing '{field}'")
    
    # Check if repo format is correct
    if '/' not in repo:
        errors.append(f"{repo}: Invalid format (should be 'project/repo-name')")

if errors:
    print("Deployment validation errors:")
    for error in errors:
        print(f"  - {error}")
    sys.exit(1)
else:
    print("  ✓ All deployments valid")
EOF
fi

# Test Harbor connectivity
echo -e "${GREEN}[7/8] Testing Harbor connectivity...${NC}"
if command -v curl &> /dev/null; then
    if curl -s -u "$HARBOR_USERNAME:$HARBOR_PASSWORD" "$HARBOR_URL/api/v2.0/ping" > /dev/null 2>&1; then
        echo -e "${GREEN}✓ Harbor is accessible${NC}"
    else
        echo -e "${YELLOW}⚠ Harbor connectivity test failed${NC}"
        echo -e "${YELLOW}  This might be due to network issues or incorrect credentials${NC}"
    fi
else
    echo -e "${YELLOW}⚠ curl not found, skipping connectivity test${NC}"
fi

# Test Kubernetes connectivity
echo -e "${GREEN}[8/8] Testing Kubernetes connectivity...${NC}"
if command -v kubectl &> /dev/null; then
    if kubectl cluster-info > /dev/null 2>&1; then
        echo -e "${GREEN}✓ Kubernetes is accessible${NC}"
    else
        echo -e "${YELLOW}⚠ Kubernetes connectivity test failed${NC}"
        echo -e "${YELLOW}  Check kubeconfig and cluster access${NC}"
    fi
else
    echo -e "${YELLOW}⚠ kubectl not found, skipping connectivity test${NC}"
fi

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Validation Complete!${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

if [ "$DEPLOYMENT_COUNT" -eq 0 ]; then
    echo -e "${YELLOW}Next steps:${NC}"
    echo "1. Edit config.json to add deployments"
    echo "2. Run validation again"
    echo "3. Install with: ./install.sh --bank <name> --harbor-url <url> --username <user> --password <pass>"
else
    echo -e "${GREEN}Configuration is valid!${NC}"
    echo ""
    echo -e "${YELLOW}Next steps:${NC}"
    echo "1. Install with: ./install.sh --bank <name> --harbor-url <url> --username <user> --password <pass>"
    echo "2. Or manually copy files and configure systemd"
fi
echo ""
