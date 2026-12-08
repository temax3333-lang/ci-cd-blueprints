#!/bin/sh
# Commit a new image tag into the manifests repository (GitOps).
# usage: update-manifest.sh <env> <namespace> <service> <image-without-tag> <tag>
# Writes previous_tag.txt in the current directory when a change is committed (used by the rollback job).
set -eu
ENV=${1:?env}; NS=${2:?namespace}; SVC=${3:?service}; IMAGE=${4:?image}; TAG=${5:?tag}
: "${MANIFESTS_REPO_URL:?set MANIFESTS_REPO_URL}"
BRANCH=${MANIFESTS_BRANCH:-main}
ORIG=$(pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if [ -n "${MANIFESTS_SSH_KEY:-}" ]; then
  cp "$MANIFESTS_SSH_KEY" "$WORK/key"; chmod 600 "$WORK/key"
  : "${MANIFESTS_KNOWN_HOSTS:?set MANIFESTS_KNOWN_HOSTS (file variable)}"
  cp "$MANIFESTS_KNOWN_HOSTS" "$WORK/known_hosts"
  export GIT_SSH_COMMAND="ssh -i $WORK/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$WORK/known_hosts -o StrictHostKeyChecking=yes"
fi

git clone --quiet --depth 1 --branch "$BRANCH" "$MANIFESTS_REPO_URL" "$WORK/repo"
DIR="$WORK/repo/apps/$NS/$SVC/overlays/$ENV"
[ -d "$DIR" ] || { echo "ERROR: $DIR not found in the manifests repo" >&2; exit 1; }

cd "$DIR"
PREV=$(awk '/newTag:/ { gsub(/"/, "", $2); print $2; exit }' kustomization.yaml)
kustomize edit set image "$IMAGE=$IMAGE:$TAG"

cd "$WORK/repo"
git config user.name "acme-ci"
git config user.email "ci@acme.local"
git add -A
if git diff --cached --quiet; then
  echo "No change: $ENV/$SVC is already on $TAG"
else
  git commit --quiet -m "deploy($ENV): $SVC $PREV -> $TAG [pipeline ${CI_PIPELINE_ID:-local}] by ${GITLAB_USER_LOGIN:-unknown}"
  n=0
  until git push --quiet origin "HEAD:$BRANCH"; do
    n=$((n + 1)); [ "$n" -ge 3 ] && { echo "ERROR: push failed 3 times" >&2; exit 1; }
    git pull --quiet --rebase origin "$BRANCH"
  done
  echo "Deployed $SVC to $ENV: $PREV -> $TAG"
  # Only record the previous tag when something changed, so a retried job cannot overwrite it with the current tag.
  printf '%s\n' "$PREV" > "$ORIG/previous_tag.txt"
fi
