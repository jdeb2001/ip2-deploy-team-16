# Kubernetes architectuur
User
  │
  ▼
[Google Cloud HTTP(S) Load Balancer]
  │  (created by Ingress)
  ▼
[GKE Cluster: team16-gke]
  ├─ Namespace: gameplatform
  │    ├─ Postgres, MySQL, RabbitMQ, Keycloak
  │    ├─ GamePlatform backend + frontend
  │    └─ Ingress: gameplatform-ingress
  └─ Namespace: tictactoe
       ├─ AI service
       ├─ TicTacToe backend + frontend
       └─ Ingress: tictactoe-ingress


## Design decisions
One GKE cluster for both GamePlatform and TicTacToe to keep infra cost and complexity low.

All data services (Postgres, MySQL, RabbitMQ, Keycloak) run as pods inside the cluster:

No Cloud SQL / managed Redis used. (need to figure out if this is going to stay this way or if we should run everything as managed services)

Good enough for the project’s scope; simpler to manage with Terraform.

Namespaces used for logical separation:

gameplatform as the main “platform” and shared infra

tictactoe as a separate app using shared RabbitMQ and its own AI microservice

GCE Ingress (GKE Standard) for external exposure:

One or more Ingresses create a Google Cloud HTTP(S) Load Balancer automatically.