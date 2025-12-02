resource "null_resource" "apply_kubernetes_manifests" {
  # Make sure the cluster exists first
  depends_on = [
    google_container_cluster.team16_cluster,
    google_container_node_pool.team16_nodes
  ]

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
