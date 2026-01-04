#!/usr/bin/env bash
set -euo pipefail

# Terraform folder
TF_ROOT="${TF_ROOT:-infra}"

# GCP / GKE
GCP_PROJECT_ID="${GCP_PROJECT_ID:-ip3-deploy-team-16}"
GKE_ZONE="${GKE_ZONE:-europe-west1-b}"
GKE_REGION="${GKE_REGION:-europe-west1}"
GKE_CLUSTER_NAME="${GKE_CLUSTER_NAME:-team16-gke}"

# Namespaces
NS_GAMEPLATFORM="${NS_GAMEPLATFORM:-gameplatform}"
NS_TICTACTOE="${NS_TICTACTOE:-tictactoe}"

# Ingress nginx yaml + app manifests
K8S_NGINX_INGRESS_YAML="${K8S_NGINX_INGRESS_YAML:-k8s/nginx/ingress-nginx.yaml}"
K8S_GAMEPLATFORM_DIR="${K8S_GAMEPLATFORM_DIR:-k8s/gameplatform}"
K8S_CHECKERS_DIR="${K8S_CHECKERS_DIR:-k8s/checkers}"
K8S_TICTACTOE_DIR="${K8S_TICTACTOE_DIR:-k8s/tictactoe}"
K8S_CHESS_DIR="${K8S_CHESS_DIR:-k8s/chess}"
K8S_ACL_YAML="${K8S_ACL_YAML:-k8s/acl/acl.yaml}"
JOB_DB_INIT_YAML="${JOB_DB_INIT_YAML:-k8s/db-init-job.yaml}"

INFRA_POSTGRES="${K8S_GAMEPLATFORM_DIR}/10-postgres.yml"
INFRA_RABBITMQ="${K8S_GAMEPLATFORM_DIR}/12-rabbitmq.yaml"

# Secret Manager secret that contains a full .env file (same as CI)
GAMEPLATFORM_SECRET_NAME="${GAMEPLATFORM_SECRET_NAME:-gameplatform-env}"

# K8s secret names
K8S_GAMEPLATFORM_SECRET="${K8S_GAMEPLATFORM_SECRET:-gameplatform-secrets}"

# ImagePullSecret for GitLab registry (same concept as CI)
K8S_REGCRED_GAMEPLATFORM="${K8S_REGCRED_GAMEPLATFORM:-gitlab-regcred-gameplatform}"
K8S_REGCRED_CHECKERS="${K8S_REGCRED_CHECKERS:-gitlab-regcred-checkers}"
K8S_REGCRED_TICTACTOE="${K8S_REGCRED_TICTACTOE:-gitlab-regcred-tictactoe}"
K8S_REGCRED_AIPLAYER_CHECKERS="${K8S_REGCRED_AIPLAYER_CHECKERS:-gitlab-regcred-aiplayer-checkers}"
K8S_REGCRED_ACL="${K8S_REGCRED_ACL:-gitlab-regcred-acl}"

CLOUDFLARE_RECORD_NAME="${CLOUDFLARE_RECORD_NAME:-gameplatform.team16.dev}"
CLOUDFLARE_CHESS_RECORD_NAME="${CLOUDFLARE_CHESS_RECORD_NAME:-chessgame.team16.dev}"

# Local env files
ENV_TF_FILE="${ENV_TF_FILE:-secrets/.env}"
ENV_APP_FILE="${ENV_APP_FILE:-secrets/gameplatform.env}"

UPDATE_SECRET="${UPDATE_SECRET:-false}"

# Timeouts / polling
WAIT_INGRESS_TIMEOUT="${WAIT_INGRESS_TIMEOUT:-300s}"
WAIT_DEPLOY_TIMEOUT="${WAIT_DEPLOY_TIMEOUT:-300s}"
LB_WAIT_RETRIES="${LB_WAIT_RETRIES:-60}"
LB_WAIT_SLEEP="${LB_WAIT_SLEEP:-5}"

info() { echo -e "\033[1;34m[INFO]\033[0m $*" >&2; }
warn() { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
err()  { echo -e "\033[1;31m[ERR ]\033[0m $*" >&2; exit 1; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || err "Missing dependency: $1"; }

require_file() {
  [[ -f "$1" ]] || err "File not found: $1"
}

cleanup() {
  :
}

trap cleanup EXIT

usage() {
  cat <<EOF
Usage:
  $(basename "$0") deploy [options]
  $(basename "$0") update-secret
  $(basename "$0") destroy

Options:
  --update-secret   Update Secret Manager from local .env before deploying
EOF
}

preflight() {
  need_cmd terraform
  need_cmd gcloud
  need_cmd kubectl
  need_cmd curl
  need_cmd jq

  [[ -d "$TF_ROOT" ]] || err "Terraform directory not found: $TF_ROOT"
  require_file "$K8S_NGINX_INGRESS_YAML"
  [[ -d "$K8S_GAMEPLATFORM_DIR" ]] || err "K8s directory not found: $K8S_GAMEPLATFORM_DIR"
}

load_tf_env() {
  if [[ -f "$ENV_TF_FILE" ]]; then
    info "Loading TF/CI env vars from $ENV_TF_FILE"
    set -a
    # shellcheck disable=SC1090
    source "$ENV_TF_FILE"
    set +a
  else
    warn "TF env file not found: $ENV_TF_FILE (continuing without it)"
  fi
}

load_app_env() {
  if [[ -f "$ENV_APP_FILE" ]]; then
    info "Loading Gameplatform env vars from $ENV_APP_FILE"
    set -a
    source "$ENV_APP_FILE"
    set +a
  else
    warn "$ENV_APP_FILE not found"
  fi
}

gcloud_login_if_needed() {
  if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | grep -q .; then
    info "No active gcloud account found. Running: gcloud auth login"
    gcloud auth login
  fi
}

configure_gcloud() {
  gcloud_login_if_needed
  info "Configuring gcloud project/region/zone"
  gcloud config set project "$GCP_PROJECT_ID" --quiet >/dev/null
  gcloud config set compute/region "$GKE_REGION" --quiet >/dev/null
  gcloud config set compute/zone "$GKE_ZONE" --quiet >/dev/null
}

terraform_apply() {
  info "Terraform init/plan/apply in $TF_ROOT"
  pushd "$TF_ROOT" >/dev/null
  terraform init
  terraform plan -out=tfplan
  terraform apply -auto-approve tfplan
  popd >/dev/null
}

terraform_destroy() {
  info "Terraform destroy in $TF_ROOT"
  pushd "$TF_ROOT" >/dev/null
  terraform init
  terraform destroy -auto-approve
  popd >/dev/null
}

get_credentials() {
  info "Fetching GKE credentials"
  gcloud container clusters get-credentials "$GKE_CLUSTER_NAME" \
    --region "$GKE_REGION" \
    --project "$GCP_PROJECT_ID" --quiet >/dev/null
  kubectl cluster-info >/dev/null
}

ensure_namespaces() {
  for ns in "$NS_GAMEPLATFORM" "$NS_TICTACTOE"; do
    kubectl get ns "$ns" >/dev/null 2>&1 || kubectl create ns "$ns" >/dev/null
  done
}

ensure_tls_secret() {
  local ns="$NS_GAMEPLATFORM"
  local secret_name="${TLS_SECRET_NAME:-gameplatform-tls}"
  local crt_secret="${TLS_CRT_SECRET_NAME:-gameplatform-tls-crt}"
  local key_secret="${TLS_KEY_SECRET_NAME:-gameplatform-tls-key}"

  info "[tls] Fetching TLS cert/key from Secret Manager"
  gcloud secrets versions access latest --secret="$crt_secret" > /tmp/cf-origin.crt
  gcloud secrets versions access latest --secret="$key_secret" > /tmp/cf-origin.key

  info "[tls] Creating/updating Kubernetes TLS secret '$secret_name' in namespace '$ns'"
  kubectl -n "$ns" create secret tls "$secret_name" \
    --cert=<(gcloud secrets versions access latest --secret="$crt_secret") \
    --key=<(gcloud secrets versions access latest --secret="$key_secret") \
    --dry-run=client -o yaml | kubectl apply -f -
}

apply_ingress_nginx() {
  info "Applying ingress-nginx manifests: $K8S_NGINX_INGRESS_YAML"
  kubectl apply -f "$K8S_NGINX_INGRESS_YAML"

  info "Waiting for ingress-nginx controller rollout"
  kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout="$WAIT_INGRESS_TIMEOUT"
}

wait_for_lb_ip() {
  info "[dns] Waiting for ingress external IP..."
  local lb_ip=""

  for i in $(seq 1 "$LB_WAIT_RETRIES"); do
    lb_ip="$(kubectl -n ingress-nginx get svc ingress-nginx-controller \
      -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"

    if [[ -n "${lb_ip:-}" ]]; then
      info "[dns] Got IP: $lb_ip"
      echo "$lb_ip"
      return 0
    fi

    info "[dns] No IP yet (attempt $i/$LB_WAIT_RETRIES), sleeping ${LB_WAIT_SLEEP}s..."
    sleep "$LB_WAIT_SLEEP"
  done

  return 1
}

upsert_cloudflare() {
  local lb_ip="$1"

  : "${CLOUDFLARE_RECORD_NAME:?Missing CLOUDFLARE_RECORD_NAME}"
  : "${CLOUDFLARE_ZONE_ID:?Missing CLOUDFLARE_ZONE_ID}"
  : "${CLOUDFLARE_API_TOKEN:?Missing CLOUDFLARE_API_TOKEN}"

  info "[dns] Upserting Cloudflare record $CLOUDFLARE_RECORD_NAME -> $lb_ip"

  # Uses jq instead of python
  local rec_id
  rec_id="$(curl -sS -X GET "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records?type=A&name=$CLOUDFLARE_RECORD_NAME" \
    -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
    -H "Content-Type: application/json" \
    | jq -r '.result[0].id // empty')"

  local body
  body="$(jq -n --arg name "$CLOUDFLARE_RECORD_NAME" --arg content "$lb_ip" \
    '{type: "A", name: $name, content: $content, ttl: 1, proxied: true}')"

  if [[ -n "$rec_id" ]]; then
    curl -sS -X PUT "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records/$rec_id" \
      -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
      -H "Content-Type: application/json" \
      --data "$body" | jq -e '.success' >/dev/null
    info "[dns] Updated existing record."
  else
    curl -sS -X POST "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records" \
      -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
      -H "Content-Type: application/json" \
      --data "$body" | jq -e '.success' >/dev/null
    info "[dns] Created new record."
  fi
}

ensure_docker_secret() {
  local secret_name="$1"
  local username="$2"
  local password="$3"

  if [[ -n "$username" && -n "$password" ]]; then
    info "[registry] Creating/updating secret $secret_name in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$secret_name" \
      --docker-server=registry.gitlab.com \
      --docker-username="$username" \
      --docker-password="$password" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] Creds missing for $secret_name (skipping)"
  fi
}

# Registry secrets (voor front- en backend images)
create_gitlab_regcreds() {

  ensure_docker_secret "${K8S_REGCRED_GAMEPLATFORM:-gitlab-regcred-gameplatform}" \
    "${TF_VAR_gitlab_deploy_username_gameplatform:-}" "${TF_VAR_gitlab_deploy_password_gameplatform:-}"
  
  ensure_docker_secret "${K8S_REGCRED_TICTACTOE:-gitlab-regcred-tictactoe}" \
    "${TF_VAR_gitlab_deploy_username_tictactoe:-}" "${TF_VAR_gitlab_deploy_password_tictactoe:-}"

  ensure_docker_secret "${K8S_REGCRED_CHECKERS:-gitlab-regcred-checkers}" \
    "${TF_VAR_gitlab_deploy_username_checkers:-}" "${TF_VAR_gitlab_deploy_password_checkers:-}"
  
  ensure_docker_secret "${K8S_REGCRED_AIPLAYER_CHECKERS:-gitlab-regcred-aiplayer-checkers}" \
    "${TF_VAR_gitlab_deploy_username_aiplayer_checkers:-}" "${TF_VAR_gitlab_deploy_password_aiplayer_checkers:-}"

  ensure_docker_secret "${K8S_REGCRED_ACL:-gitlab-regcred-acl}" \
    "${TF_VAR_gitlab_deploy_username_acl:-}" "${TF_VAR_gitlab_deploy_password_acl:-}"

  if [[ -n "${SPRING_DATASOURCE_USERNAME:-}" && -n "${SPRING_DATASOURCE_PASSWORD:-}" ]]; then
    # rabbitmq secrets
    kubectl -n "$NS_GAMEPLATFORM" create secret generic "rabbitmq-secrets" \
      --from-literal=username="$SPRING_DATASOURCE_USERNAME" \
      --from-literal=password="$SPRING_DATASOURCE_PASSWORD" \
      --dry-run=client -o yaml | kubectl apply -f -
  fi
}


# Secret Manager update (optional)
# If UPDATE_SECRET=true, push ENV_APP_FILE as a new version to Secret Manager.
# This allows a deployer to "promote" local changes into the shared source of truth.
maybe_update_secretmanager_from_app_env() {
  if [[ "$UPDATE_SECRET" != "true" ]]; then
    info "[secrets] UPDATE_SECRET != true, skipping upload."
    return 0
  fi
  require_file "$ENV_APP_FILE"
  
  info "[secrets] Uploading $ENV_APP_FILE to Secret Manager ($GAMEPLATFORM_SECRET_NAME)"
  if ! gcloud secrets describe "$GAMEPLATFORM_SECRET_NAME" >/dev/null 2>&1; then
    gcloud secrets create "$GAMEPLATFORM_SECRET_NAME" --replication-policy="automatic" >/dev/null
  fi
  gcloud secrets versions add "$GAMEPLATFORM_SECRET_NAME" --data-file="$ENV_APP_FILE" >/dev/null
}

apply_k8s_secret_direct() {
  info "[secrets] Applying K8s Secret/$K8S_GAMEPLATFORM_SECRET from Secret Manager"
  
  kubectl -n "$NS_GAMEPLATFORM" create secret generic "$K8S_GAMEPLATFORM_SECRET" \
    --from-env-file=<(gcloud secrets versions access latest --secret="$GAMEPLATFORM_SECRET_NAME") \
    --dry-run=client -o yaml | kubectl apply -f -
}


# Apply gameplatform manifests and wait for rollouts
apply_gameplatform_manifests() {
  info "[k8s] Applying manifests: $K8S_GAMEPLATFORM_DIR"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_GAMEPLATFORM_DIR"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_CHECKERS_DIR"
}

wait_rollouts() {
  info "[k8s] Waiting for deployments in $NS_GAMEPLATFORM"
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/idp-keycloak --timeout="$WAIT_DEPLOY_TIMEOUT" || true
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/backend-app  --timeout="$WAIT_DEPLOY_TIMEOUT" || true
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/frontend-app --timeout="$WAIT_DEPLOY_TIMEOUT" || true
}



show_status() {
  info "[k8s] Ingress:"
  kubectl -n "$NS_GAMEPLATFORM" get ingress -o wide || true

  info "[k8s] Pods:"
  kubectl -n "$NS_GAMEPLATFORM" get pods -o wide || true
}

apply_db_init_job() {
  info "[db-init] Recreating db init job from $JOB_DB_INIT_YAML"
  # kubectl -n "$NS_GAMEPLATFORM" delete job db-init-gameplatform --ignore-not-found=true
  kubectl -n "$NS_GAMEPLATFORM" apply -f "$JOB_DB_INIT_YAML"

  if ! kubectl -n "$NS_GAMEPLATFORM" wait --for=condition=complete job/db-init-gameplatform --timeout="$WAIT_DEPLOY_TIMEOUT"; then
    kubectl -n "$NS_GAMEPLATFORM" logs job/db-init-gameplatform --all-containers=true || true
    err "[db-init] Job failed"
  fi
}

wait_for_rabbitmq_exchange() {
  local ns="$1"
  local vhost="${2:-/}"
  local exchange="${3:-game-exchange}"
  local timeout_seconds="${4:-120}"

  info "[rabbitmq] Waiting for exchange '$exchange' in vhost '$vhost' (timeout ${timeout_seconds}s)..."

  local start
  start="$(date +%s)"

  while true; do
    local rabbit_pod
    rabbit_pod="$(kubectl -n "$ns" get pod -l app=rabbitmq -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"

    if [[ -n "${rabbit_pod:-}" ]]; then
      if kubectl -n "$ns" exec "$rabbit_pod" -- rabbitmqctl list_exchanges -p "$vhost" name 2>/dev/null \
        | awk '{print $1}' | grep -qx "$exchange"; then
        info "[rabbitmq] Exchange '$exchange' is present."
        return 0
      fi
    fi

    local now
    now="$(date +%s)"
    if (( now - start >= timeout_seconds )); then
      warn "[rabbitmq] Timed out waiting for exchange '$exchange'. Continuing anyway."
      return 1
    fi

    sleep 2
  done
}

restart_checkers_safely() {
  local ns="$1"

  # Wait for rabbit + topology that checkers needs
  wait_for_rabbitmq_exchange "$ns" "/" "game-exchange" 180 || true

  info "[checkers] Restarting checkers-backend after RabbitMQ topology is ready..."
  kubectl -n "$ns" rollout restart deployment/checkers-backend || warn "Could not restart checkers-backend"
  kubectl -n "$ns" rollout status deployment/checkers-backend --timeout="$WAIT_DEPLOY_TIMEOUT" || true
}

reset_gameplatform_schema() {
  info "[db] Resetting schema gameplatform (dev/test only)"
  kubectl -n "$NS_GAMEPLATFORM" exec deploy/app-postgres -- \
    psql -U user -d gameplatform -v ON_ERROR_STOP=1 -c "
      DROP SCHEMA IF EXISTS gameplatform CASCADE;
      CREATE SCHEMA gameplatform;
    "
}

wait_for_platform_healthy() {
  info "[wait] Waiting for gameplatform backend to be healthy..."

  kubectl -n "$NS_GAMEPLATFORM" run tmp-healthcheck \
    --rm -i --restart=Never \
    --image=curlimages/curl:8.5.0 -- \
    sh -c '
      for i in $(seq 1 120); do
        code=$(curl -s -o /dev/null -w "%{http_code}" \
          http://backend-app:8080/actuator/health || true)
        if [ "$code" = "200" ]; then
          echo "✔ platform is healthy"
          exit 0
        fi
        echo "waiting for platform... ($i/120) got $code"
        sleep 2
      done
      echo "✖ platform never became healthy"
      exit 1
    '
}

wait_for_platform_db_ready() {
  local ns="$1"
  local timeout_seconds="${2:-180}"

  info "[wait] Waiting for platform DB schema/tables to exist (timeout ${timeout_seconds}s)..."
  local start now
  start="$(date +%s)"

  while true; do
    # Query Postgres directly (in-cluster) to see if schema + table exists
    if kubectl -n "$ns" exec deploy/app-postgres -- \
      psql -U "${POSTGRES_USER:-user}" -d "${POSTGRES_DB:-gameplatform}" -tAc \
      "SELECT to_regclass('gameplatform.games') IS NOT NULL;" 2>/dev/null | grep -q t; then
      info "[wait] gameplatform.games exists."
      return 0
    fi

    now="$(date +%s)"
    if (( now - start >= timeout_seconds )); then
      warn "[wait] Timed out waiting for DB tables."
      return 1
    fi
    sleep 3
  done
}

wait_for_games_registered() {
  local ns="$1"
  local expected="${2:-1}"
  local timeout_seconds="${3:-240}"

  info "[wait] Waiting for >= ${expected} games to be registered (timeout ${timeout_seconds}s)..."
  local start now
  start="$(date +%s)"

  while true; do
    local count
    # CHANGED: Added "| head -n 1 | tr -cd '0-9'" to strip the "pod deleted" message and newlines
    count="$(kubectl -n "$ns" run "tmp-gamescheck-$(date +%s)" \
      --rm -i --restart=Never \
      --image=python:3.11-alpine -- \
      sh -c 'python - << "PY"
import json,urllib.request
data=urllib.request.urlopen("http://backend-app:8080/api/platform/games").read().decode()
print(len(json.loads(data)))
PY' 2>/dev/null | head -n 1 | tr -cd '0-9' || echo 0)"

    # Safety check: if count is empty (e.g. connection failed), treat it as 0
    [[ -z "$count" ]] && count=0

    if [[ "$count" -ge "$expected" ]]; then
      info "[wait] Games registered: $count"
      return 0
    fi

    now="$(date +%s)"
    if (( now - start >= timeout_seconds )); then
      warn "[wait] Timed out waiting for games (have $count, expected $expected)."
      return 1
    fi

    info "[wait] Have $count/$expected games, waiting..."
    sleep 3
  done
}

wait_for_rabbitmq_queue_consumer() {
  local ns="$1"
  local vhost="${2:-/}"
  local queue="${3:-game-online}"
  local timeout_seconds="${4:-180}"

  info "[rabbitmq] Waiting for queue '$queue' to have a consumer in vhost '$vhost' (timeout ${timeout_seconds}s)..."
  local start now
  start="$(date +%s)"

  while true; do
    local rabbit_pod
    rabbit_pod="$(kubectl -n "$ns" get pod -l app=rabbitmq -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"

    if [[ -n "${rabbit_pod:-}" ]]; then
      # output: name messages_ready messages_unacknowledged consumers
      # we want the "consumers" column > 0 for our queue
      local consumers
      consumers="$(
        kubectl -n "$ns" exec "$rabbit_pod" -- \
          rabbitmqctl list_queues -p "$vhost" name consumers 2>/dev/null \
        | awk -v q="$queue" '$1==q {print $2}'
      )"

      if [[ -n "${consumers:-}" ]] && [[ "$consumers" -ge 1 ]]; then
        info "[rabbitmq] Queue '$queue' has consumers=$consumers."
        return 0
      fi
    fi

    now="$(date +%s)"
    if (( now - start >= timeout_seconds )); then
      warn "[rabbitmq] Timed out waiting for consumer on queue '$queue'."
      return 1
    fi
    sleep 2
 
  done
}


restart_games_safely() {
  local ns="$1"

  # Exchange + platform consumer ready
  wait_for_rabbitmq_exchange "$ns" "/" "game-exchange" 180 || true
  wait_for_rabbitmq_queue_consumer "$ns" "/" "game-online" 180 || true

  info "[games] Restarting game backends to republish 'online' events..."
  kubectl -n "$ns" rollout restart deployment/tictactoe-backend 2>/dev/null || warn "No tictactoe-backend deployment?"
  kubectl -n "$ns" rollout restart deployment/checkers-backend 2>/dev/null || warn "No checkers-backend deployment?"
  kubectl -n "$ns" rollout restart deployment/chessgame-backend 2>/dev/null || warn "No chessgame-backend deployment?"

  kubectl -n "$ns" rollout status deployment/tictactoe-backend --timeout="$WAIT_DEPLOY_TIMEOUT" 2>/dev/null || true
  kubectl -n "$ns" rollout status deployment/checkers-backend  --timeout="$WAIT_DEPLOY_TIMEOUT" 2>/dev/null || true
  kubectl -n "$ns" rollout status deployment/chessgame-backend  --timeout="$WAIT_DEPLOY_TIMEOUT" 2>/dev/null || true
}


wait_for_deploy_exists() {
  local ns="$1"
  local deploy="$2"
  local timeout_seconds="${3:-120}"

  info "[wait] Waiting for deployment/$deploy to exist (timeout ${timeout_seconds}s)..."
  local start now
  start="$(date +%s)"

  while true; do
    if kubectl -n "$ns" get deploy "$deploy" >/dev/null 2>&1; then
      return 0
    fi
    now="$(date +%s)"
    if (( now - start >= timeout_seconds )); then
      return 1
    fi
    sleep 2
  done
}

wait_for_deploy_ready() {
  local ns="$1"
  local deploy="$2"
  local timeout="${3:-300s}"

  wait_for_deploy_exists "$ns" "$deploy" 120 || {
    warn "[wait] deployment/$deploy did not appear."
    return 1
  }

  kubectl -n "$ns" rollout status "deployment/$deploy" --timeout="$timeout" || {
    warn "[wait] deployment/$deploy did not become ready."
    return 1
  }
  return 0
}





# Main flows
do_deploy() {
  # 1) Load TF vars / CI vars from secrets/.env (if present)
  load_tf_env
  load_app_env

  if [[ -n "${TF_VAR_credentials_file:-}" ]]; then
  export GOOGLE_APPLICATION_CREDENTIALS="${GOOGLE_APPLICATION_CREDENTIALS:-$TF_VAR_credentials_file}"
  info "Using SA key file: $TF_VAR_credentials_file"
  fi

  # 2) gcloud config/login
  configure_gcloud

  # 3) Optional: push local app env to Secret Manager (new version)
  maybe_update_secretmanager_from_app_env

  # 4) Terraform provision infra
  terraform_apply

  # 5) Get kube credentials + ensure namespaces exist
  get_credentials
  ensure_namespaces
  ensure_tls_secret

  # 6) Install ingress-nginx and wait ready
  apply_ingress_nginx

  # 7) Wait for LB IP and optionally update Cloudflare DNS
  if lb_ip="$(wait_for_lb_ip)"; then
    CLOUDFLARE_RECORD_NAME="${CLOUDFLARE_RECORD_NAME:-gameplatform.team16.dev}"
    upsert_cloudflare "$lb_ip"
    CLOUDFLARE_RECORD_NAME="${CLOUDFLARE_CHESS_RECORD_NAME:-chessgame.team16.dev}"
    upsert_cloudflare "$lb_ip"
  else
    warn "[dns] ingress external IP never appeared; skipping Cloudflare step."
  fi

  # 8) Create GitLab registry imagePullSecret (if TF_VAR creds present)
  create_gitlab_regcreds

  # 9) Fetch app env from Secret Manager -> apply as K8s Secret
  apply_k8s_secret_direct

  # STAGE 1: INFRASTRUCTURE
  info "[k8s] Launching Core Infrastructure (Postgres, RabbitMQ)"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$INFRA_POSTGRES"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$INFRA_RABBITMQ"

  info "[k8s] Waiting for Postgres..."
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/app-postgres --timeout="$WAIT_DEPLOY_TIMEOUT"

  reset_gameplatform_schema

  info "[k8s] Waiting for RabbitMQ..."
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/rabbitmq --timeout="$WAIT_DEPLOY_TIMEOUT"

  # STAGE 2: Database initialization
  info "[k8s] Running DB initialization now"
  apply_db_init_job

  # STAGE 3: applications and restarts
  info "[k8s] Applying gameplatform first"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_GAMEPLATFORM_DIR"
  # wait for backend to be ready
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/backend-app --timeout="$WAIT_DEPLOY_TIMEOUT"
  wait_for_platform_healthy

  # ensure rabbit topology is up
  wait_for_rabbitmq_exchange "$NS_GAMEPLATFORM" "/" "game-exchange" 180 || true
  wait_for_rabbitmq_queue_consumer "$NS_GAMEPLATFORM" "/" "game-online" 180 || true

  # wait for database tables to be created
  wait_for_platform_db_ready "$NS_GAMEPLATFORM" 240 || true

  # THEN deploy the games
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_CHECKERS_DIR"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_TICTACTOE_DIR"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_CHESS_DIR"
  kubectl apply -n "$NS_GAMEPLATFORM" -f "$K8S_ACL_YAML"

  wait_for_deploy_ready "$NS_GAMEPLATFORM" "tictactoe-backend" "$WAIT_DEPLOY_TIMEOUT" || true
  wait_for_deploy_ready "$NS_GAMEPLATFORM" "checkers-backend" "$WAIT_DEPLOY_TIMEOUT" || true
  wait_for_deploy_ready "$NS_GAMEPLATFORM" "chessgame-backend" "$WAIT_DEPLOY_TIMEOUT" || true
  wait_for_deploy_ready "$NS_GAMEPLATFORM" "acl-backend" "$WAIT_DEPLOY_TIMEOUT" || true

  restart_games_safely "$NS_GAMEPLATFORM"

  wait_for_games_registered "$NS_GAMEPLATFORM" 2 240 || true

  # STAGE 4: final verification
  info "[k8s] Waiting for rollouts"

  # now wait for the rest to roll out
  wait_rollouts

  # 11) Show status
  info "[k8s] Status:"
  show_status

  info "Deploy done."
}

do_update_secret_only() {
  load_tf_env
  configure_gcloud
  UPDATE_SECRET="true"
  maybe_update_secretmanager_from_app_env
  info "Secret Manager update done."
}

do_destroy() {
  load_tf_env
  configure_gcloud
  terraform_destroy
  info "Destroy done."
}


# Entrypoint
cmd="${1:-deploy}"

# --update-secret zal de .env secret op GCP updaten met de versie die je lokaal op je PC hebt draaien
if [[ "$cmd" == "--update-secret" ]]; then
  cmd="deploy"
  UPDATE_SECRET="true"
fi

case "$cmd" in
  deploy)
    if [[ "${2:-}" == "--update-secret" ]]; then
      UPDATE_SECRET="true"
    fi
    preflight
    do_deploy
    ;;
  update-secret)
    preflight
    do_update_secret_only
    ;;
  destroy)
    preflight
    do_destroy
    ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    err "Unknown command: $cmd (use --help)"
    ;;
esac

