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

usage() {
  cat <<EOF
Usage:
  ./deploy_local.sh deploy
  ./deploy_local.sh deploy --update-secret
  ./deploy_local.sh update-secret
  ./deploy_local.sh destroy

Key env vars:
  ENV_TF_FILE      (default: secrets/.env)
  ENV_APP_FILE     (default: secrets/gameplatform.env)
  UPDATE_SECRET    (default: false)

Cloudflare DNS upsert (optional, only if set):
  CLOUDFLARE_RECORD_NAME
  CLOUDFLARE_ZONE_ID
  CLOUDFLARE_API_TOKEN

GitLab registry creds for imagePullSecret (optional, only if set):
  TF_VAR_gitlab_deploy_username_gameplatform
  TF_VAR_gitlab_deploy_password_gameplatform
EOF
}

preflight() {
  need_cmd terraform
  need_cmd gcloud
  need_cmd kubectl
  need_cmd curl
  need_cmd python3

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
  gcloud config set project "$GCP_PROJECT_ID" >/dev/null
  gcloud config set compute/region "$GKE_REGION" >/dev/null
  gcloud config set compute/zone "$GKE_ZONE" >/dev/null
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
    --project "$GCP_PROJECT_ID" >/dev/null
  kubectl cluster-info >/dev/null
}

ensure_namespaces() {
  kubectl get ns "$NS_GAMEPLATFORM" >/dev/null 2>&1 || kubectl create ns "$NS_GAMEPLATFORM" >/dev/null
  kubectl get ns "$NS_TICTACTOE"   >/dev/null 2>&1 || kubectl create ns "$NS_TICTACTOE"   >/dev/null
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
    --cert=/tmp/cf-origin.crt \
    --key=/tmp/cf-origin.key \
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

  local rec_id
  rec_id="$(curl -sS -X GET \
    "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records?type=A&name=$CLOUDFLARE_RECORD_NAME" \
    -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
    -H "Content-Type: application/json" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); r=d.get('result',[]); print(r[0]['id'] if r else '')")"

  local body
  body="$(python3 -c "import json; print(json.dumps({
    'type':'A',
    'name':'$CLOUDFLARE_RECORD_NAME',
    'content':'$lb_ip',
    'ttl':1,
    'proxied': True
  }))")"

  if [[ -n "$rec_id" ]]; then
    curl -sS -X PUT "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records/$rec_id" \
      -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
      -H "Content-Type: application/json" \
      --data "$body" \
      | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('success'), d" >/dev/null
    info "[dns] Updated existing record."
  else
    curl -sS -X POST "https://api.cloudflare.com/client/v4/zones/$CLOUDFLARE_ZONE_ID/dns_records" \
      -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
      -H "Content-Type: application/json" \
      --data "$body" \
      | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('success'), d" >/dev/null
    info "[dns] Created new record."
  fi
}

# Registry secrets (voor front- en backend images)
create_gitlab_regcreds() {
  # Gameplatform regcred
  if [[ -n "${TF_VAR_gitlab_deploy_username_gameplatform:-}" && -n "${TF_VAR_gitlab_deploy_password_gameplatform:-}" ]]; then
    info "[registry] Creating/updating docker-registry secret $K8S_REGCRED_GAMEPLATFORM in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$K8S_REGCRED_GAMEPLATFORM" \
      --docker-server=registry.gitlab.com \
      --docker-username="$TF_VAR_gitlab_deploy_username_gameplatform" \
      --docker-password="$TF_VAR_gitlab_deploy_password_gameplatform" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] gameplatform deploy creds not set; skipping $K8S_REGCRED_GAMEPLATFORM."
  fi

  # Tictactoe regcred
  if [[ -n "${TF_VAR_gitlab_deploy_username_tictactoe:-}" && -n "${TF_VAR_gitlab_deploy_password_tictactoe:-}" ]]; then
    info "[registry] Creating/updating docker-registry secret $K8S_REGCRED_TICTACTOE in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$K8S_REGCRED_TICTACTOE" \
      --docker-server=registry.gitlab.com \
      --docker-username="$TF_VAR_gitlab_deploy_username_tictactoe" \
      --docker-password="$TF_VAR_gitlab_deploy_password_tictactoe" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] tictactoe deploy creds not set; skipping $K8S_REGCRED_TICTACTOE."
  fi

  # Checkers regcred
  if [[ -n "${TF_VAR_gitlab_deploy_username_checkers:-}" && -n "${TF_VAR_gitlab_deploy_password_checkers:-}" ]]; then
    info "[registry] Creating/updating docker-registry secret $K8S_REGCRED_CHECKERS in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$K8S_REGCRED_CHECKERS" \
      --docker-server=registry.gitlab.com \
      --docker-username="$TF_VAR_gitlab_deploy_username_checkers" \
      --docker-password="$TF_VAR_gitlab_deploy_password_checkers" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] checkers deploy creds not set; skipping $K8S_REGCRED_CHECKERS."
  fi

  # Checkers AI Player regcred
  if [[ -n "${TF_VAR_gitlab_deploy_username_aiplayer_checkers:-}" && -n "${TF_VAR_gitlab_deploy_password_aiplayer_checkers:-}" ]]; then
    info "[registry] Creating/updating docker-registry secret $K8S_REGCRED_AIPLAYER_CHECKERS in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$K8S_REGCRED_AIPLAYER_CHECKERS" \
      --docker-server=registry.gitlab.com \
      --docker-username="$TF_VAR_gitlab_deploy_username_aiplayer_checkers" \
      --docker-password="$TF_VAR_gitlab_deploy_password_aiplayer_checkers" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] AI player checkers deploy creds not set; skipping $K8S_REGCRED_AIPLAYER_CHECKERS."
  fi

  # ACL regcred
  if [[ -n "${TF_VAR_gitlab_deploy_username_acl:-}" && -n "${TF_VAR_gitlab_deploy_password_acl:-}" ]]; then
    info "[registry] Creating/updating docker-registry secret $K8S_REGCRED_ACL in $NS_GAMEPLATFORM"
    kubectl -n "$NS_GAMEPLATFORM" create secret docker-registry "$K8S_REGCRED_ACL" \
      --docker-server=registry.gitlab.com \
      --docker-username="$TF_VAR_gitlab_deploy_username_acl" \
      --docker-password="$TF_VAR_gitlab_deploy_password_acl" \
      --docker-email="devnull@example.com" \
      --dry-run=client -o yaml | kubectl apply -f -
  else
    warn "[registry] ACL deploy creds not set, skipping $K8S_REGCRED_ACL"
  fi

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
    info "[secrets] UPDATE_SECRET=false, skipping Secret Manager update."
    return 0
  fi

  require_file "$ENV_APP_FILE"

  info "[secrets] Updating Secret Manager secret '$GAMEPLATFORM_SECRET_NAME' from '$ENV_APP_FILE'"
  info "[secrets] This creates a NEW secret version (requires secretmanager.versions.add permission)."

 
  if ! gcloud secrets describe "$GAMEPLATFORM_SECRET_NAME" >/dev/null 2>&1; then
    warn "[secrets] Secret '$GAMEPLATFORM_SECRET_NAME' does not exist; creating it."
    gcloud secrets create "$GAMEPLATFORM_SECRET_NAME" --replication-policy="automatic" >/dev/null
  fi

  gcloud secrets versions add "$GAMEPLATFORM_SECRET_NAME" --data-file="$ENV_APP_FILE" >/dev/null
  info "[secrets] Secret updated: added new version."
}


# Fetch the app env file from Secret Manager to /tmp (same as CI),
# then create/update Kubernetes secret from that env file.
fetch_secretmanager_env_to_tmp() {
  local tmpfile="/tmp/gameplatform.env"
  info "[secrets] Fetching Secret Manager secret: $GAMEPLATFORM_SECRET_NAME -> $tmpfile"
  gcloud secrets versions access latest --secret="$GAMEPLATFORM_SECRET_NAME" > "$tmpfile"

  info "[secrets] Keys in env file:"
  cut -d= -f1 "$tmpfile" | sed '/^\s*$/d' | sort >&2

  echo "$tmpfile"
}

apply_k8s_secret_from_envfile() {
  local envfile="$1"
  info "[secrets] Applying K8s Secret/$K8S_GAMEPLATFORM_SECRET from env file (CI parity)"
  kubectl -n "$NS_GAMEPLATFORM" create secret generic "$K8S_GAMEPLATFORM_SECRET" \
    --from-env-file="$envfile" \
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
  #HARDCODED VOORLOPIG, FIX DIT LATER
  local job_yaml="k8s/db-init-job.yaml"
  info "[db-init] Recreating db init job"
  kubectl -n "$NS_GAMEPLATFORM" delete job db-init-gameplatform --ignore-not-found=true
  kubectl -n "$NS_GAMEPLATFORM" apply -f "$job_yaml"

  if ! kubectl -n "$NS_GAMEPLATFORM" wait --for=condition=complete job/db-init-gameplatform --timeout="$WAIT_DEPLOY_TIMEOUT"; then
    kubectl -n "$NS_GAMEPLATFORM" logs job/db-init-gameplatform --all-containers=true || true
    err "[db-init] Job failed"
  fi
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

  # TLS
  ensure_tls_secret

  # 6) Install ingress-nginx and wait ready
  apply_ingress_nginx

  # 7) Wait for LB IP and optionally update Cloudflare DNS
  if lb_ip="$(wait_for_lb_ip)"; then
    upsert_cloudflare "$lb_ip"
  else
    warn "[dns] ingress external IP never appeared; skipping Cloudflare step."
  fi

  # 8) Create GitLab registry imagePullSecret (if TF_VAR creds present)
  create_gitlab_regcreds

  # 9) Fetch app env from Secret Manager -> apply as K8s Secret
  envfile="$(fetch_secretmanager_env_to_tmp)"
  apply_k8s_secret_from_envfile "$envfile"

  # 10) Apply K8s manifests and wait
  apply_gameplatform_manifests

  # wait for postgres first
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/app-postgres --timeout="$WAIT_DEPLOY_TIMEOUT"

  # run DB init job (schema + grants)
  apply_db_init_job

  # IMPORTANT: restart backend so Hibernate runs after schema exists
  kubectl -n "$NS_GAMEPLATFORM" rollout restart deployment/backend-app
  kubectl -n "$NS_GAMEPLATFORM" rollout status deployment/backend-app --timeout="$WAIT_DEPLOY_TIMEOUT"

  # now rollout the rest
  wait_rollouts

  # 11) Show status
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

