#!/bin/sh
# Wait until Argo CD has synced and the app is healthy.
# usage: wait-argocd.sh <env> <namespace> <service>
# env: ARGOCD_SERVER, ARGOCD_AUTH_TOKEN (per environment). Skipped if ARGOCD_SERVER is unset.
set -eu
ENV=${1:?env}; NS=${2:?namespace}; SVC=${3:?service}
if [ -z "${ARGOCD_SERVER:-}" ]; then
  echo "ARGOCD_SERVER not set: not waiting for Argo CD (health check below still runs)"; exit 0
fi
APP="$ENV-$NS-$SVC"
argocd app get "$APP" --refresh --grpc-web > /dev/null
argocd app wait "$APP" --sync --health --timeout "${ARGOCD_TIMEOUT:-300}" --grpc-web
