# Harbor Polling CD - Reusable Blueprint

A generic, bank-agnostic continuous deployment solution that polls Harbor registry for new image tags and automatically deploys them to Kubernetes.

## Features

✅ **Automatic Deployment:** Detects new semantic version tags and updates deployments  
✅ **Health Checks:** Verifies deployment health after update (configurable timeout)  
✅ **Auto-Rollback:** Automatically rolls back if health check fails  
✅ **Failed Tag Tracking:** Records failed tags and skips them until newer tag appears (prevents infinite rollback loop)  
✅ **Semantic Versioning:** Only deploys tags matching configurable pattern (e.g., v1.0.0, 1.0.0, 1.0.0-rc1)  
✅ **Tag Filtering:** Ignores non-semantic tags like `latest`, `dev`, `test-123`  
✅ **Service Pause/Resume:** Per-service pause/resume commands for ConfigMap coordination  
✅ **Backup:** Automatic backup before every deployment  
✅ **Logging:** Comprehensive logging of all actions  
✅ **Bank-Agnostic:** Works with any Harbor registry and Kubernetes cluster  

## Quick Start

### 1. Prerequisites

- Linux server with Python 3.6+
- Kubernetes cluster access (kubectl configured)
- Harbor registry access
- pip3 installed

### 2. Installation

```bash
# Clone or copy the blueprint
cd harbor-polling-cd-blueprint

# Make scripts executable
chmod +x scripts/*.sh
chmod +x scripts/harbor-polling-cd.py

# Install for your bank
./scripts/install.sh \
  --bank acme \
  --harbor-url https://harbor.example.com \
  --username admin \
  --password yourpassword \
  --install-dir /home/user/harbor-webhook
```

### 3. Configure Deployments

Edit the configuration file:

```bash
nano /home/user/harbor-webhook/config.json
```

Add your deployments to the `deployments` section:

```json
{
  "deployments": {
    "project/service-name": {
      "namespace": "kubernetes-namespace",
      "deployment": "deployment-name",
      "container": "container-name",
      "paused": false,
      "requires_configmap": false
    }
  }
}
```

### 4. Validate Configuration

```bash
./scripts/validate-config.sh /home/user/harbor-webhook/config.json
```

### 5. Start Service

```bash
sudo systemctl start harbor-polling-cd
sudo systemctl status harbor-polling-cd
```

### 6. Monitor

```bash
tail -f /var/log/harbor-polling-cd.log
```

## Configuration

### Config File Structure

```json
{
  "harbor": {
    "url": "https://harbor.bank.com",
    "username": "username",
    "password": "password"
  },
  "paths": {
    "backup_dir": "/home/user/harbor-webhook/backups",
    "state_file": "/home/user/harbor-webhook/failed-tags.json",
    "pause_file": "/home/user/harbor-webhook/paused-services.json",
    "log_file": "/var/log/harbor-polling-cd.log",
    "script_dir": "/home/user/harbor-webhook"
  },
  "settings": {
    "poll_interval": 60,
    "health_check_timeout": 300,
    "tag_pattern": "^v?\\d+\\.\\d+\\.\\d+(-[a-zA-Z0-9._-]+)?$"
  },
  "deployments": {
    "project/repo-name": {
      "namespace": "namespace",
      "deployment": "deployment-name",
      "container": "container-name",
      "paused": false,
      "requires_configmap": false
    }
  }
}
```

### Finding Deployment Information

**Get container name:**
```bash
kubectl get deployment <deployment-name> -n <namespace> -o jsonpath='{.spec.template.spec.containers[*].name}'
```

**Get Harbor repo path:**
```bash
kubectl get deployment <deployment-name> -n <namespace> -o jsonpath='{.spec.template.spec.containers[*].image}'
```
Repo path is everything before the `:tag`

## Usage

### Pause/Resume Services

```bash
# Pause auto-deploy for a service
python3 /home/user/harbor-webhook/harbor-polling-cd.py --pause project/repo-name

# Resume auto-deploy
python3 /home/user/harbor-webhook/harbor-polling-cd.py --resume project/repo-name

# List paused services
python3 /home/user/harbor-webhook/harbor-polling-cd.py --list-paused
```

### Manual Rollback

```bash
# Stop service first
sudo systemctl stop harbor-polling-cd

# Rollback deployment
kubectl rollout undo deployment/<deployment-name> -n <namespace>

# Or apply backup
kubectl apply -f /home/user/harbor-webhook/backups/<namespace>_<deployment>_<timestamp>.yaml

# Restart service
sudo systemctl start harbor-polling-cd
```

### Clear Failed Tags

```bash
# View failed tags
cat /home/user/harbor-webhook/failed-tags.json

# Clear all failed tags
rm /home/user/harbor-webhook/failed-tags.json

# Or edit to remove specific entries
nano /home/user/harbor-webhook/failed-tags.json
```

## Tag Patterns

### Default Pattern
```
^v?\d+\.\d+\.\d+(-[a-zA-Z0-9._-]+)?$
```

**Accepts:**
- `v1.0.0`, `1.0.0`
- `v1.0.1`, `1.0.1`
- `v2.3.4`, `2.3.4`
- `1.0.0-rc1` (pre-release)
- `9.4.62-acme` (environment suffix)

**Rejects:**
- `latest`
- `dev`
- `test-123`
- `1.0` (incomplete version)

### Custom Patterns

Edit `tag_pattern` in config.json:

```json
{
  "settings": {
    "tag_pattern": "^release-\\d+\\.\\d+$"
  }
}
```

## Troubleshooting

### Service won't start

```bash
# Check status
sudo systemctl status harbor-polling-cd

# Check logs
journalctl -u harbor-polling-cd -f

# Check config
./scripts/validate-config.sh /home/user/harbor-webhook/config.json
```

### Deployment not updating

1. Check if service is running: `systemctl status harbor-polling-cd`
2. Check logs: `tail -f /var/log/harbor-polling-cd.log`
3. Verify Harbor has new tags
4. Check if service is paused: `python3 harbor-polling-cd.py --list-paused`
5. Check if tag is in failed-tags.json

### Health check failures

1. Check deployment status: `kubectl get deployment <name> -n <namespace>`
2. Check pod logs: `kubectl logs <pod-name> -n <namespace>`
3. Check events: `kubectl get events -n <namespace>`
4. Verify readiness probes are configured correctly

### Harbor connectivity issues

```bash
# Test Harbor API
curl -u username:password https://harbor-url/api/v2.0/ping

# Check SSL certificate
openssl s_client -connect harbor-url:443
```

## Security

- **Config file permissions:** `chmod 600 config.json`
- **Do not commit config.json** to version control
- **Use environment variables** for sensitive data if possible
- **Rotate Harbor credentials** regularly
- **Restrict file permissions** on script and config

## File Structure

```
harbor-polling-cd-blueprint/
├── scripts/
│   ├── harbor-polling-cd.py      # Main polling script
│   ├── install.sh                # Generic installer
│   └── validate-config.sh        # Config validator
├── templates/
│   └── config.template.json      # Config template
├── docs/
│   └── README.md                 # This file
└── README.md                     # Quick start guide
```

## Support

For issues or questions:
1. Check logs: `/var/log/harbor-polling-cd.log`
2. Validate config: `./scripts/validate-config.sh config.json`
3. Check service status: `systemctl status harbor-polling-cd`

## License

Internal use only. Contact your DevOps team for support.

## Version

1.0.0 - Initial release
