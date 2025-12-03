resource "null_resource" "gitlab_registry_secret_gameplatform" {
    depends_on = [
        google_container_cluster.team16_cluster
    ]
    
    provisioner "local-exec" {
        interpreter = ["/bin/bash", "-c"]
        command = <<-EOT
            set -euo pipefail

            gcloud container clusters get-credentials team16-gke \
            --zone ${var.zone} \
            --project ${var.project_id}

            # Ensure namespace exists
            kubectl get namespace gameplatform >/dev/null 2>&1 || \
            kubectl create namespace gameplatform || true


            kubectl -n gameplatform create secret docker-registry gitlab-regcred-gameplatform \
            --docker-server=registry.gitlab.com \
            --docker-username='${var.gitlab_deploy_username_gameplatform}' \
            --docker-password='${var.gitlab_deploy_password_gameplatform}' \
            --docker-email='devnull@example.com' \
            --dry-run=client -o yaml | kubectl apply -f -


        EOT

    }
}

resource "null_resource" "gitlab_registry_secret_tictactoe" {
  depends_on = [
    google_container_cluster.team16_cluster
    ]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command = <<-EOT
      gcloud container clusters get-credentials team16-gke \
        --zone ${var.zone} \
        --project ${var.project_id}

        # Ensure namespace exists
        kubectl get namespace gameplatform >/dev/null 2>&1 || \
        kubectl create namespace gameplatform || true

      kubectl -n gameplatform create secret docker-registry gitlab-regcred-tictactoe \
        --docker-server=registry.gitlab.com \
        --docker-username='${var.gitlab_deploy_username_tictactoe}' \
        --docker-password='${var.gitlab_deploy_password_tictactoe}' \
        --docker-email='devnull@example.com' \
        --dry-run=client -o yaml | kubectl apply -f -
    EOT
  }
}

resource "null_resource" "gameplatform_secrets" {
  depends_on = [
    google_container_cluster.team16_cluster,
    google_container_node_pool.team16_nodes,
  ]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command = <<-EOT
      set -euo pipefail

      gcloud container clusters get-credentials team16-gke \
        --zone ${var.zone} \
        --project ${var.project_id}

      # Ensure namespace exists
      kubectl get namespace gameplatform >/dev/null 2>&1 || \
      kubectl create namespace gameplatform 2>/dev/null || true

      # Create/update the secret from your .env file
      kubectl -n gameplatform create secret generic gameplatform-secrets \
        --from-env-file=../secrets/gameplatform.env \
        --dry-run=client -o yaml | kubectl apply -f -
    EOT
  }
}


resource "null_resource" "ingress_nginx" {
  depends_on = [
    google_container_cluster.team16_cluster,
    google_container_node_pool.team16_nodes,
  ]

  triggers = {
    always_run = timestamp()
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command = <<-EOT
      set -euo pipefail

      gcloud container clusters get-credentials ${google_container_cluster.team16_cluster.name} \
        --zone ${google_container_cluster.team16_cluster.location} \
        --project ${var.project_id}

      kubectl apply -f ../k8s/nginx/ingress-nginx.yaml
    EOT
  }
}

resource "null_resource" "wait_ingress_nginx" {
  depends_on = [
    null_resource.ingress_nginx,
  ]

  triggers = {
    always_run = timestamp()
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command = <<-EOT
      set -euo pipefail

      echo "[ingress] Waiting for ingress-nginx controller to be Available..."
      gcloud container clusters get-credentials ${google_container_cluster.team16_cluster.name} \
        --zone ${google_container_cluster.team16_cluster.location} \
        --project ${var.project_id}

      kubectl -n ingress-nginx wait \
        --for=condition=Available deployment/ingress-nginx-controller \
        --timeout=300s

      echo "[ingress] Waiting for admission webhook service endpoints..."

      # Now wait until the admission service actually has endpoints
      for i in {1..60}; do
        # Will print the first endpoint IP if it exists, or nothing otherwise
        EP_IP=$(kubectl -n ingress-nginx get endpoints ingress-nginx-controller-admission \
          -o jsonpath='{.subsets[0].addresses[0].ip}' 2>/dev/null || true)

        if [ -n "$EP_IP" ]; then
          echo "[ingress] Admission service has endpoints: $EP_IP"
          break
        fi

        echo "[ingress] No endpoints yet, sleeping 5s..."
        sleep 5
      done

      echo "[ingress] Controller + admission webhook are ready."
    EOT
  }
}



resource "null_resource" "apply_kubernetes_manifests" {
  # Make sure the cluster exists first
  depends_on = [
    google_container_cluster.team16_cluster,
    google_container_node_pool.team16_nodes,
    null_resource.gitlab_registry_secret_gameplatform,
    null_resource.gitlab_registry_secret_tictactoe,
    null_resource.gameplatform_secrets,
    null_resource.wait_ingress_nginx
  ]

  triggers = {
    always_run = timestamp()
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]

    command = <<EOT
set -e

echo "[k8s] Getting GKE credentials..."
gcloud container clusters get-credentials ${google_container_cluster.team16_cluster.name} \
  --zone ${google_container_cluster.team16_cluster.location} \
  --project ${var.project_id}

echo "[k8s] Applying namespace first..."
kubectl apply -f ../k8s/00-namespace.yml


echo "[k8s] Applying all manifests..."
kubectl apply -f ../k8s

echo "[k8s] Done."
EOT
  }
}
