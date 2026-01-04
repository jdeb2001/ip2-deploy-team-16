# deploy-team-16
In deze repository zitten verschillende bestanden die de Terraform infrastructuur mogelijk maken, samen met de K8S Manifest files. Ook voorzien we hier een full deploy script, waarmee we niet enkel via GitLab CI kunnen deployen, maar ook lokaal indien gewenst, zonder dat dit conflicten tussen staten.

## Infrastructuur
Bij ons draait eigenlijk alles op 1 cluster, en voorzien we een stuk of 2 nodes. De nodepool wordt via Terraform gedefinieerd met een vaste node count (momenteel ±2 nodes). Autoscaling is bewust uitgeschakeld om kosten en complexiteit te beperken.
Onze cluster draait **regionaal** i.p.v. zonaal. Zo houden we de kosten zo veel mogelijk naar beneden.
Om HTTPS-verbindingen te voorzien, maken wij gebruik van een Cloudflare Origin Certificate die we in Google Secret Manager steken en dan op zijn beurt meegeven aan onze nginx ingress. Het Cloudflare Origin Certificate is enkel geldig tussen Cloudflare en onze ingress en wordt niet publiek vertrouwd zoals een Let’s Encrypt certificaat.

Onze infrastructuur is opgedeeld in een heleboel verschillende microservices. Elke game heeft zijn eigen front en backend, en mogelijke ingressen die hiervoor nodig zijn. In de k8s folder is de architectuur hiervoor ook zo op deze manier ingedeeld hiervoor. 

## Slimme Deployment Strategie (Race Condition Handling)
Omdat onze architectuur Event-Driven is (via RabbitMQ), is de opstartvolgorde cruciaal. Ons full_deploy.sh script bevat logica om race conditions tijdens de opstart te voorkomen:

- Infra Eerst: Postgres en RabbitMQ worden eerst gezond verklaard.

- Platform & Topology: Het script wacht tot de backend de RabbitMQ Exchanges heeft aangemaakt én tot er actieve Consumers zijn op de queues.

- Game Registratie: Pas wanneer het platform gegarandeerd luistert, worden de games (her)start. Dit garandeert dat hun "I am online" events correct verwerkt worden.

- Verificatie: Het script eindigt pas als er daadwerkelijk games geregistreerd zijn in de database API.

## Prerequisites
- Google Cloud SDK
- Terraform
- Kubernetes/kubectl
- jq
- Python

Zorg ervoor dat je minstens 2 .env bestanden voorziet met de volgende variabelen (UPDATE DEZE TEGEN FINAL VERSION):
- .env
    - TF_VAR_gitlab_deploy_username_gameplatform
    - TF_VAR_gitlab_deploy_password_gameplatform
    - TF_VAR_gitlab_deploy_username_tictactoe
    - TF_VAR_gitlab_deploy_password_tictactoe
    - TF_VAR_gitlab_deploy_username_checkers
    - TF_VAR_gitlab_deploy_password_checkers
    - TF_VAR_gitlab_deploy_username_aiplayer_checkers
    - TF_VAR_gitlab_deploy_password_aiplayer_checkers
    - TF_VAR_gitlab_deploy_username_acl
    - TF_VAR_gitlab_deploy_password_acl
    - TF_VAR_cloudflare_api_token
    - TF_VAR_cloudflare_zone_id

    - TF_VAR_credentials_file 
    - GOOGLE_APPLICATION_CREDENTIALS
    Deze twee moeten beiden verwijzen naar een JSON file die verwijst naar een SA met voldoende rechten om te kunnen deployen

    - CLOUDFLARE_API_TOKEN
    - CLOUDFLARE_ZONE_ID
    - CLOUDFLARE_RECORD_NAME

- gameplatform.env

Postgres configuratie:
    - POSTGRES_USER
    - POSTGRES_PASSWORD
    - POSTGRES_DB

Backend configuratie:
    - SPRING_DATASOURCE_USERNAME
    - SPRING_DATASOURCE_PASSWORD
    - SPRING_DATASOURCE_URL
    - SPRING_MAIL_HOST
    - SPRING_MAIL_PORT
    - SPRING_MAIL_USERNAME
    - SPRING_MAIL_PASSWORD
    - SPRING_MAIL_PROPERTIES_MAIL_SMTP_AUTH
    - SPRING_MAIL_PROPERTIES_MAIL_SMTP_STARTTLS_ENABLE
    - SPRING_MAIL_PROPERTIES_MAIL_SMTP_STARTTLS_REQURE
    - SPRING_JPA_HIBERNATE_DDL_AUTO

Stripe configuratie (voor backend):
    - PAYMENT_REDIRECT_URL
    - PAYMENT_CATALOG_API_URL

RabbitMQ configuratie:
    - RABBITMQ_DEFAULT_PASS
    - RABBITMQ_DEFAULT_PASSWORD
    - RABBITMQ_DEFAULT_USER

Keycloak + MySQL configuratie:
    - KEYCLOAK_ADMIN
    - KEYCLOAK_ADMIN_PASSWORD
    - MYSQL_DATABASE
    - MYSQL_USER
    - MYSQL_PASSWORD
    - MYSQL_ROOT_PASSWORD
    - KC_DB_USERNAME
    - KC_DB_PASSWORD
    - KC_HTTP_RELATIVE_PATH


## Gebruik
### Via script
In de root zie je **full_deploy.sh** staan. Door het volgende uit te voeren:

```bash
./full_deploy.sh
```

zal alles beginnen. Gcloud wordt afgestemd op het project ID naar keuze (in het script), Terraform begint met zijn infrastructuur op te zetten, en de K8S manifests worden een voor een uitgevoerd.

Indien je alles wilt neerhalen, kan je het volgende uitvoeren:

```bash
./full_deploy.sh destroy
```

Dit haalt dan weer alles neer van infrastructuur.

Om een single source of truth te voorzien op het vlak van secrets, maken we in dit script (en in CI/CD) gebruik van Google Secret Manager. Het kan echter zijn misschien met dat het project groter wordt dat we nog enkele services gaan moeten definiëren. We voorzien dus ook een optie om deze .env op Secret Manager te updaten, dat kan je doen door:

```bash
./full_deploy.sh --update-secret
```

uit te voeren. 

### Via GitLab CI/CD
Onze pipeline is semi-automatisch om onbedoelde infrastructuurwijzigingen te voorkomen.

Ga in GitLab naar Build > Pipelines > Run Pipeline.

Kies de main branch.

Voeg de variabele toe: RUN_DEPLOY met waarde true.

De pipeline voert eerst een terraform plan uit. Na controle moet je manueel de apply en k8s-deploy jobs starten.