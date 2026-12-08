#!/usr/bin/env python3
import subprocess
import time
import urllib.request
import json
import os
import ssl
import base64
import re
import sys
import argparse
from packaging import version

# Load configuration
CONFIG_FILE = os.path.join(os.path.dirname(__file__), "config.json")

def load_config():
    """Load configuration from config.json"""
    if not os.path.exists(CONFIG_FILE):
        log(f"ERROR: Config file not found: {CONFIG_FILE}")
        sys.exit(1)
    
    try:
        with open(CONFIG_FILE, "r") as f:
            return json.load(f)
    except Exception as e:
        log(f"ERROR: Failed to load config file: {e}")
        sys.exit(1)

# Global config
config = load_config()

# Extract config values
HARBOR_URL = config["harbor"]["url"]
HARBOR_USERNAME = config["harbor"]["username"]
HARBOR_PASSWORD = config["harbor"]["password"]

LOG_FILE = config["paths"]["log_file"]
BACKUP_DIR = config["paths"]["backup_dir"]
STATE_FILE = config["paths"]["state_file"]
PAUSE_FILE = config["paths"]["pause_file"]

POLL_INTERVAL = config["settings"]["poll_interval"]
HEALTH_CHECK_TIMEOUT = config["settings"]["health_check_timeout"]
TAG_PATTERN = config["settings"]["tag_pattern"]

DEPLOYMENT_MAP = config["deployments"]

def log(message):
    with open(LOG_FILE, "a") as f:
        f.write(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {message}\n")

def load_failed_tags():
    """Load failed tags from state file"""
    if os.path.exists(STATE_FILE):
        try:
            with open(STATE_FILE, "r") as f:
                return json.load(f)
        except Exception as e:
            log(f"WARNING: Failed to load state file: {e}")
    return {}

def save_failed_tags(failed_tags):
    """Save failed tags to state file"""
    try:
        os.makedirs(os.path.dirname(STATE_FILE), exist_ok=True)
        with open(STATE_FILE, "w") as f:
            json.dump(failed_tags, f, indent=2)
    except Exception as e:
        log(f"ERROR: Failed to save state file: {e}")

def record_failed_tag(repo, tag):
    """Record a failed tag to prevent retry"""
    failed_tags = load_failed_tags()
    if repo not in failed_tags:
        failed_tags[repo] = []
    if tag not in failed_tags[repo]:
        failed_tags[repo].append(tag)
        save_failed_tags(failed_tags)
        log(f"RECORDED: Failed tag {tag} for {repo}")

def clear_failed_tags(repo):
    """Clear failed tags for a repo when newer tag appears"""
    failed_tags = load_failed_tags()
    if repo in failed_tags:
        del failed_tags[repo]
        save_failed_tags(failed_tags)
        log(f"CLEARED: Failed tags for {repo}")

def is_tag_failed(repo, tag):
    """Check if a tag has failed before"""
    failed_tags = load_failed_tags()
    return tag in failed_tags.get(repo, [])

def load_paused_services():
    """Load paused services from state file"""
    if os.path.exists(PAUSE_FILE):
        try:
            with open(PAUSE_FILE, "r") as f:
                return json.load(f)
        except Exception as e:
            log(f"WARNING: Failed to load pause file: {e}")
    return []

def save_paused_services(paused_services):
    """Save paused services to state file"""
    try:
        os.makedirs(os.path.dirname(PAUSE_FILE), exist_ok=True)
        with open(PAUSE_FILE, "w") as f:
            json.dump(paused_services, f, indent=2)
    except Exception as e:
        log(f"ERROR: Failed to save pause file: {e}")

def is_service_paused(repo):
    """Check if a service is paused"""
    paused_services = load_paused_services()
    return repo in paused_services

def get_current_deployment_image(namespace, deployment):
    result = subprocess.run(
        ["kubectl", "get", "deployment", deployment, "-n", namespace, 
         "-o", "jsonpath='{.spec.template.spec.containers[*].image}'"],
        capture_output=True, text=True
    )
    return result.stdout.strip("'")

def get_harbor_tags(project, repo):
    url = f"{HARBOR_URL}/api/v2.0/projects/{project}/repositories/{repo}/artifacts"
    try:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        auth_str = f"{HARBOR_USERNAME}:{HARBOR_PASSWORD}"
        b64_auth = base64.b64encode(auth_str.encode()).decode()
        req = urllib.request.Request(url)
        req.add_header("Authorization", f"Basic {b64_auth}")
        with urllib.request.urlopen(req, context=ctx) as response:
            data = json.loads(response.read().decode())
            tags = []
            for artifact in data:
                for tag in artifact.get("tags", []):
                    tag_name = tag["name"]
                    # Filter tags by pattern (only semantic versions)
                    if re.match(TAG_PATTERN, tag_name):
                        tags.append(tag_name)
            return tags
    except Exception as e:
        log(f"ERROR: Failed to get Harbor tags: {e}")
    return []

def get_latest_semantic_version(tags):
    """Get the latest semantic version from a list of tags"""
    if not tags:
        return None
    
    # Sort by semantic version
    sorted_tags = sorted(tags, key=lambda x: version.parse(x.lstrip('v')))
    return sorted_tags[-1]

def backup_deployment(namespace, deployment):
    timestamp = time.strftime("%Y%m%d_%H%M%S")
    backup_file = f"{BACKUP_DIR}/{namespace}_{deployment}_{timestamp}.yaml"
    os.makedirs(BACKUP_DIR, exist_ok=True)
    log(f"Backing up deployment: {deployment} in namespace: {namespace}")
    result = subprocess.run(
        ["kubectl", "get", "deployment", deployment, "-n", namespace, "-o", "yaml"],
        capture_output=True, text=True
    )
    if result.returncode == 0:
        with open(backup_file, "w") as f:
            f.write(result.stdout)
        log(f"SUCCESS: Backup saved to {backup_file}")
        return backup_file
    return None

def check_deployment_health(namespace, deployment, timeout=HEALTH_CHECK_TIMEOUT):
    """Check if deployment is healthy after update"""
    log(f"Checking deployment health: {deployment} in namespace: {namespace}")
    
    # Wait for rollout to complete
    result = subprocess.run(
        ["kubectl", "rollout", "status", f"deployment/{deployment}", 
         "-n", namespace, "--timeout", f"{timeout}s"],
        capture_output=True, text=True
    )
    
    if result.returncode == 0:
        log(f"SUCCESS: Deployment {deployment} is healthy")
        return True
    else:
        log(f"ERROR: Deployment {deployment} failed health check: {result.stderr}")
        return False

def rollback_deployment(namespace, deployment):
    """Rollback deployment to previous version"""
    log(f"Rolling back deployment: {deployment} in namespace: {namespace}")
    result = subprocess.run(
        ["kubectl", "rollout", "undo", f"deployment/{deployment}", "-n", namespace],
        capture_output=True, text=True
    )
    if result.returncode == 0:
        log(f"SUCCESS: Deployment {deployment} rolled back")
        return True
    else:
        log(f"ERROR: Failed to rollback deployment {deployment}: {result.stderr}")
        return False

def update_deployment(namespace, deployment, container, image, repo):
    """Update deployment with health check and auto-rollback"""
    log(f"Updating deployment: {deployment} with image: {image}")
    backup_file = backup_deployment(namespace, deployment)
    
    if not backup_file:
        log(f"ERROR: Failed to backup deployment {deployment}, aborting update")
        return False
    
    result = subprocess.run(
        ["kubectl", "set", "image", f"deployment/{deployment}", 
         f"{container}={image}", "-n", namespace],
        capture_output=True, text=True
    )
    
    if result.returncode != 0:
        log(f"ERROR: Failed to update deployment: {result.stderr}")
        return False
    
    log(f"SUCCESS: Deployment updated to {image}")
    
    # Check health after update
    if check_deployment_health(namespace, deployment):
        log(f"SUCCESS: Deployment {deployment} is healthy after update")
        return True
    else:
        log(f"WARNING: Deployment {deployment} failed health check, rolling back...")
        if rollback_deployment(namespace, deployment):
            log(f"SUCCESS: Deployment {deployment} rolled back to previous version")
            # Record failed tag to prevent retry
            tag = image.split(":")[-1]
            record_failed_tag(repo, tag)
        else:
            log(f"ERROR: Failed to rollback deployment {deployment}")
        return False

def pause_service(repo):
    """Pause auto-deploy for a service (for ConfigMap updates)"""
    if repo in DEPLOYMENT_MAP:
        paused_services = load_paused_services()
        if repo not in paused_services:
            paused_services.append(repo)
            save_paused_services(paused_services)
            log(f"PAUSED: Auto-deploy for {repo}")
        else:
            log(f"ALREADY PAUSED: {repo}")

def resume_service(repo):
    """Resume auto-deploy for a service"""
    if repo in DEPLOYMENT_MAP:
        paused_services = load_paused_services()
        if repo in paused_services:
            paused_services.remove(repo)
            save_paused_services(paused_services)
            log(f"RESUMED: Auto-deploy for {repo}")
        else:
            log(f"NOT PAUSED: {repo}")

def main():
    parser = argparse.ArgumentParser(description="Harbor Polling CD")
    parser.add_argument("--pause", help="Pause auto-deploy for a service")
    parser.add_argument("--resume", help="Resume auto-deploy for a service")
    parser.add_argument("--list-paused", action="store_true", help="List paused services")
    args = parser.parse_args()
    
    # Handle pause/resume commands
    if args.pause:
        pause_service(args.pause)
        return
    if args.resume:
        resume_service(args.resume)
        return
    if args.list_paused:
        paused = load_paused_services()
        if paused:
            print("Paused services:")
            for repo in paused:
                print(f"  - {repo}")
        else:
            print("No services are paused")
        return
    
    log("Starting Harbor polling CD")
    log(f"Harbor URL: {HARBOR_URL}")
    log(f"Tag pattern: {TAG_PATTERN}")
    log(f"Health check timeout: {HEALTH_CHECK_TIMEOUT}s")
    log(f"Poll interval: {POLL_INTERVAL}s")
    log(f"State file: {STATE_FILE}")
    log(f"Pause file: {PAUSE_FILE}")
    log(f"Deployments configured: {len(DEPLOYMENT_MAP)}")
    
    while True:
        for repo, config in DEPLOYMENT_MAP.items():
            # Skip paused services (check file-based state)
            if is_service_paused(repo):
                log(f"SKIPPING: {repo} is paused")
                continue
            
            namespace = config["namespace"]
            deployment = config["deployment"]
            container = config["container"]
            
            current_image = get_current_deployment_image(namespace, deployment)
            log(f"Current image: {current_image}")
            
            project, repo_name = repo.split("/", 1)
            tags = get_harbor_tags(project, repo_name)
            log(f"Available tags (filtered): {tags}")
            
            if tags:
                latest_tag = get_latest_semantic_version(tags)
                if not latest_tag:
                    log(f"WARNING: No valid semantic version tags found for {repo}")
                    continue
                
                # Check if this tag has failed before
                if is_tag_failed(repo, latest_tag):
                    log(f"SKIPPING: Tag {latest_tag} for {repo} previously failed, waiting for newer tag")
                    continue
                
                latest_image = f"{HARBOR_URL.replace('https://', '')}/{repo}:{latest_tag}"
                
                if latest_image != current_image:
                    log(f"New tag detected: {latest_tag}. Updating...")
                    # Clear failed tags when we find a newer tag
                    clear_failed_tags(repo)
                    update_deployment(namespace, deployment, container, latest_image, repo)
        
        log(f"Sleeping for {POLL_INTERVAL} seconds...")
        time.sleep(POLL_INTERVAL)

if __name__ == "__main__":
    main()
