data "kubernetes_service" "ingress_nginx" {
  metadata {
    name      = "ingress-nginx-controller"
    namespace = "ingress-nginx"
  }

  depends_on = [null_resource.wait_ingress_nginx]
}

resource "cloudflare_record" "gameplatform" {
  zone_id = var.cloudflare_zone_id

  # "gameplatform" → will create gameplatform.yourdomain.com
  name = "gameplatform"

  type  = "A"
  value = data.kubernetes_service.ingress_nginx.status[0].load_balancer[0].ingress[0].ip

  ttl     = 1         # auto
  proxied = true      # orange cloud = Cloudflare proxy + HTTPS

  depends_on = [data.kubernetes_service.ingress_nginx]
}



