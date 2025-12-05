# Gebruik dit script om onze .env files te importeren, zo worden de variabelen ineens juist ingevuld
set -a
source ../secrets/.env
source ../secrets/gameplatform.env
set +a

terraform "$@"