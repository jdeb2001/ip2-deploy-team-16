# deploy-team-16
Dit is de repository waarin de verschillende K8s YAML files in bijgehouden zullen worden voor te deployen (team 16 specifiek).

Elke .yml file moet ook gedeployed worden. Dat kan je doen door dit te doen:

```bash
# 1. Namespace
kubectl apply -f 00-namespace.yaml

# 2. Config & secrets
kubectl apply -f 01-secrets.yaml
kubectl apply -f 02-configmap.yaml

# 3. Databases
kubectl apply -f 10-postgres.yaml
kubectl apply -f 11-mysql.yaml

# 4. Identity + apps
kubectl apply -f 20-keycloak.yaml
kubectl apply -f 30-backend.yaml
kubectl apply -f 40-frontend.yaml

# 5. Ingress
kubectl apply -f 50-ingress.yaml
```

Vergeet niet volgende waarden zelf bij te houden en aan te vullen in CI/CD op GitLab waar nodig (Dit kan veranderen: update de readme waar nodig):
# Keycloak admin credentials
KEYCLOAK_ADMIN: CHANGEME
KEYCLOAK_ADMIN_PASSWORD: CHANGEME

# Keycloak DB (MySQL) credentials
KC_DB_USERNAME: CHANGEME
KC_DB_PASSWORD: CHANGEME
MYSQL_ROOT_PASSWORD: CHANGEME
MYSQL_DATABASE: CHANGEME
MYSQL_USER: CHANGEME
MYSQL_PASSWORD: CHANGEME

# Postgres app DB credentials
POSTGRES_USER: CHANGEME
POSTGRES_PASSWORD: CHANGEME
POSTGRES_DB: CHANGEME

# Spring datasource credentials
SPRING_DATASOURCE_USERNAME: CHANGEME
SPRING_DATASOURCE_PASSWORD: CHANGEME