# deploy-team-16
In deze repository zitten verschillende bestanden die de Terraform infrastructuur mogelijk maken, samen met de K8S Manifest files. Ook voorzien we hier een full deploy script, waarmee we niet enkel via GitLab CI kunnen deployen, maar ook lokaal indien gewenst, zonder dat dit conflicten tussen staten.

## Infrastructuur
Bij ons draait eigenlijk alles op 1 cluster, en voorzien we een stuk of 2 nodes. De nodepool wordt via Terraform gedefinieerd met een vaste node count (momenteel ±2 nodes). Autoscaling is bewust uitgeschakeld om kosten en complexiteit te beperken.
Onze cluster draait **regionaal** i.p.v. zonaal. Zo houden we de kosten zo veel mogelijk naar beneden.
Om HTTPS-verbindingen te voorzien, maken wij gebruik van een Cloudflare Origin Certificate die we in Google Secret Manager steken en dan op zijn beurt meegeven aan onze nginx ingress. Het Cloudflare Origin Certificate is enkel geldig tussen Cloudflare en onze ingress en wordt niet publiek vertrouwd zoals een Let’s Encrypt certificaat.


## Prerequisites
- Google Cloud SDK
- Terraform
- Kubernetes/kubectl
- Python

Zorg ervoor dat je minstens 2 .env bestanden voorziet met de volgende variabelen (UPDATE DEZE TEGEN FINAL VERSION):
- .env
    - TF_VAR_gitlab_deploy_username_gameplatform
    - TF_VAR_gitlab_deploy_password_gameplatform
    - TF_VAR_gitlab_deploy_username_tictactoe
    - TF_VAR_gitlab_deploy_password_tictactoe


    - TF_VAR_cloudflare_api_token
    - TF_VAR_cloudflare_zone_id

    - TF_VAR_credentials_file
    - GOOGLE_APPLICATION_CREDENTIALS

    - CLOUDFLARE_API_TOKEN
    - CLOUDFLARE_ZONE_ID
    - CLOUDFLARE_RECORD_NAME

- gameplatform.env
    - POSTGRES_USER
    - POSTGRES_PASSWORD
    - POSTGRES_DB
    - SPRING_DATASOURCE_USERNAME
    - SPRING_DATASOURCE_PASSWORD
    - SPRING_DATASOURCE_URL
    - SPRING_JPA_HIBERNATE_DDL_AUTO

    - RABBITMQ_HOST
    - RABBITMQ_PORT
    - RABBITMQ_USERNAME
    - RABBITMQ_PASSWORD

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

### Via CI/CD Pipeline
Onze CI staat ingesteld dat deze enkel manueel opgestart kan worden. Dit omdat het nogal onpraktisch is in onze situatie als na elke push naar main de infrastructuur zichzelf terug opbouwt.
(moeten we rolling updates voorzien?)

Je kan ons project via GitLab deployen door naar Build --> Pipeline --> New Pipeline te gaan. Dan maak je een nieuwe pipeline aan op Main en als enige argument geef je mee:

```
RUN_DEPLOY --> true
```

Elke stap is voorlopig ook manueel. Eerst moet je wachten tot terraform plan uitvoert zonder fouten, dan kan je de terraform apply job uitvoeren. Zodra die klaar is, kan je dan alles deployen via de k8s deploy job. Er is dan ook nog een destroy job voorziet, die zoals de naam het zegt alles terug neerhaalt.