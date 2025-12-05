# deploy-team-16
Dit is de repository waarin de verschillende K8s YAML files in bijgehouden zullen worden voor te deployen (team 16 specifiek).

Terraform deployed nu zelf elke .yml file die in de /k8s folder staat. Vergeet echter NIET om een .env te voorzien met volgende variabelen:
TF_VAR_gitlab_deploy_username_gameplatform
TF_VAR_gitlab_deploy_password_gameplatform
TF_VAR_gitlab_deploy_username_tictactoe
TF_VAR_gitlab_deploy_password_tictactoe

Voor elke variabele doe je tijdelijk "export TF_VAR_..." alvorens terraform apply te runnen. (dit moet nog aangepast en op een betere manier kunnen) 

Vergeet niet volgende waarden zelf bij te houden en aan te vullen in CI/CD op GitLab waar nodig (Dit kan veranderen: update de readme waar nodig):
## Keycloak admin credentials
KEYCLOAK_ADMIN: CHANGEME
KEYCLOAK_ADMIN_PASSWORD: CHANGEME

## Keycloak DB (MySQL) credentials
KC_DB_USERNAME: CHANGEME
KC_DB_PASSWORD: CHANGEME
MYSQL_ROOT_PASSWORD: CHANGEME
MYSQL_DATABASE: CHANGEME
MYSQL_USER: CHANGEME
MYSQL_PASSWORD: CHANGEME

## Postgres app DB credentials
POSTGRES_USER: CHANGEME
POSTGRES_PASSWORD: CHANGEME
POSTGRES_DB: CHANGEME

## Spring datasource credentials
SPRING_DATASOURCE_USERNAME: CHANGEME
SPRING_DATASOURCE_PASSWORD: CHANGEME
SPRING_DATASOURCE_URL: CHANGEME