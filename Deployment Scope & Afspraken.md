#  Deployment Scope & Afspraken – Team 13

## 1. Scope – Wat wordt door Ops gedaan?

Het Ops-team voorziet de volledige deployment-infrastructuur voor elk Dev-team:

- Team 13  
- Team 16  
- Team 17  
- Team 20  



### 1.1 Kubernetes (Production)

- Aanmaken en configureren van een Kubernetes-cluster in Google Cloud via Terraform  
- Voor elk Dev-team een eigen namespace voorzien  
- Deployments, Services en Ingress configureren op basis van aangeleverde container-images  
- Logging & basis monitoring voorzien  
  - Uptime  
  - Pod status  
  - Logs  



### 1.2 Docker Compose (Local Testing)

- Ops levert een standaard template voor Docker Compose  
- Dev vult services, poorten en volumes zelf in  



### 1.3 Container Image Integratie

- Ops geeft aan welke container registry gebruikt wordt  
- Ops configureert pull-secrets en toegang in Kubernetes  
- Ops doet final deployment van de test- en productie-image  



### 1.4 Database & Extra Services

Ops maakt via Terraform noodzakelijke GCP-resources aan zoals:

- Managed Database (Cloud SQL Postgres/MySQL)  
- Object Storage (bucket) voor persistent assets  
- Redis/Cache indien door Dev gevraagd  



## 2. Specificaties & Requirements – Input die Dev moet aanleveren

Deadline: **22/11**



### 2.1 Container Images

- Image voor test (`:test`)  
- Image voor productie (`:latest` of `:prod`)  
- Gehost in de afgesproken container registry  

**Vereiste:** image moet zelfstandig starten zonder manuele interventie.



### 2.2 Deployment Requirements Document

Dev-teams leveren een korte specificatie.

#### Minimale verplichte informatie

| Vereiste | Door Dev aan te leveren |
|---------|--------------------------|
| **Naam van de service** | bv. `game-api`, `frontend`, `matchmaker` |
| **Poorten** | Welke poorten luistert de app? |
| **Environment variables** | URL DB, secrets, API keys, mode, debug, … |
| **Persistent storage** | Nodig? Hoeveel volume? |
| **Healthcheck URL** | bv. `/health`, `/ready` |
| **External routes / paths** | bv. `/api/*`, `/game/*` |
| **Resource requirements** | Min/max memory/CPU? |



### 2.3 Docker Compose File

- Dev maakt compose file voor lokaal testen  
- Ops valideert deze enkel voor compatibiliteit met cloud deployment  



## 3. Deployment Contacts

| Team | Contact Dev | Contact Ops |
|------|--------------|--------------|
| **Dev Team 13** |  |  |
| **Dev Team 16** | Team16 | Jules Debbaut & Assia Amghar |
| **Dev Team 17** | … | … |
| **Dev Team 20** | … | … |



## 6. Availability – Verwachtingen voor beschikbaarheid

- **Dinsdag en vrijdag** tijdens lesmomenten  
- Tussentijdse support via Discord  



## 7. Extra Clausules

**Clausule 1:**  
Team 16 behoudt zich het recht voor om, in overleg met het Ops-team, aanvullende wijzigingen, verduidelijkingen of uitbreidingen aan te vragen met betrekking tot de beschreven deployment-infrastructuur.

**Clausule 2:**  
Team 16 verwacht dat het DevOps-team één vaste contactpersoon aanwijst die verantwoordelijk is voor alle communicatie tussen Team 16 en DevOps. Deze contactpersoon is, binnen redelijke grenzen, beschikbaar tijdens de afgesproken supportmomenten en staat in voor tijdige terugkoppeling.



## Handtekening ISB-Team

**Anass El Hamdaoui**  
**Jules Debbaut**  
**Haron Badaoui**  
**Dounia Arroun**  
**Assia Amghar**



## Handtekening Dev-Team 13

**Stijn Van der Haegen**  
**Brett Deswert**  
**Kane Cant**  
**Oumaima Arbi**  
**Mathias Leys**
