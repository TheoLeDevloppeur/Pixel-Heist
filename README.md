# Pixel Heist

Un « Pac-Man inversé » en pixel art : vous êtes un cambrioleur dans un musée.
Volez toutes les œuvres sans vous faire repérer par les gardes, puis filez par la sortie.

Le jeu tient dans **un seul fichier** (`index.html`) : HTML, CSS et JavaScript, sans librairie ni asset externe.
Pour y jouer en local, il suffit d'ouvrir `index.html` dans un navigateur.

| Fichier | Rôle |
|---|---|
| `index.html` | Le jeu complet |
| `Dockerfile` | Image `nginx:alpine` qui sert le jeu |
| `docker-compose.yml` | Conteneur `pixel-heist`, sans port publié, sur le réseau externe `proxy` |
| `nginx.conf` | Configuration minimale : gzip et en-têtes de cache |

---

## 1. Commandes Docker

À lancer sur le serveur Debian, dans le dossier du projet (là où se trouve `docker-compose.yml`).

```bash
# Construire l'image et lancer le conteneur en arrière-plan
docker compose up -d --build

# Vérifier que le conteneur tourne (STATUS doit finir par « healthy »)
docker compose ps

# Voir les logs (Ctrl+C pour quitter)
docker compose logs -f pixel-heist

# Mettre à jour après une modification de index.html
git pull                      # ou copiez le nouveau index.html par scp / sftp
docker compose up -d --build  # reconstruit l'image et remplace le conteneur

# Arrêter et supprimer le conteneur
docker compose down

# Nettoyer les anciennes images devenues inutiles
docker image prune -f
```

Aucun port n'est publié sur l'hôte : le jeu n'est joignable que par Nginx Proxy Manager, via le réseau `proxy`.
Pour le tester depuis ce réseau :

```bash
docker run --rm --network proxy curlimages/curl -sI http://pixel-heist
```

> Avec l'ancienne version de Compose, remplacez `docker compose` par `docker-compose`.

---

## 2. Créer le réseau Docker « proxy » (s'il n'existe pas)

```bash
# Crée le réseau seulement s'il n'existe pas encore
docker network inspect proxy >/dev/null 2>&1 || docker network create proxy

# Vérifier
docker network ls | grep proxy
```

**Nginx Proxy Manager doit être sur ce même réseau.** Deux possibilités :

- **Rapide** : le brancher à la main (remplacez `npm` par le nom réel du conteneur, voir `docker ps`).
  ```bash
  docker network connect proxy npm
  ```
- **Durable** (recommandé, survit à une recréation du conteneur) : dans le `docker-compose.yml` de NPM, ajoutez :
  ```yaml
  services:
    app:                       # le service NPM
      # ...
      networks:
        - proxy

  networks:
    proxy:
      external: true
  ```
  puis `docker compose up -d` dans le dossier de NPM.

Vérifiez que les deux conteneurs y sont bien :

```bash
docker network inspect proxy --format '{{range .Containers}}{{.Name}} {{end}}'
```

---

## 3. Configurer le Proxy Host dans Nginx Proxy Manager

Interface d'administration de NPM : `http://IP_DU_SERVEUR:81`.

1. **Hosts → Proxy Hosts → Add Proxy Host**
2. Onglet **Details** :
   - **Domain Names** : `monjeu.duckdns.org` (votre sous-domaine, voir la section 4)
   - **Scheme** : `http`
   - **Forward Hostname / IP** : `pixel-heist`
   - **Forward Port** : `80`
   - Cochez **Block Common Exploits** (et **Cache Assets** si vous voulez)
   - *Websockets Support* : inutile pour ce jeu
3. Onglet **SSL** :
   - **SSL Certificate** : *Request a new SSL Certificate* (Let's Encrypt)
   - Cochez **Force SSL** et **HTTP/2 Support** (**HSTS** si vous voulez)
   - Renseignez votre e-mail et acceptez les conditions de Let's Encrypt
4. **Save**. Au bout de quelques secondes, le certificat est émis et le jeu répond sur `https://monjeu.duckdns.org`.

Si le certificat échoue, c'est presque toujours que le port 80 n'atteint pas NPM depuis Internet (section 4), ou que le sous-domaine ne pointe pas encore vers votre IP publique.

> Le nom `pixel-heist` n'est résolu que si NPM et le jeu partagent le réseau `proxy`.
> Une erreur **502 Bad Gateway** signifie en général que ce n'est pas le cas.

---

## 4. Sous-domaine gratuit DuckDNS et redirection des ports de la box

### 4.1 Créer le sous-domaine

1. Allez sur <https://www.duckdns.org> et connectez-vous (GitHub, Google, Reddit…).
2. Choisissez un nom, par ex. `monjeu`, puis cliquez **add domain** : vous obtenez `monjeu.duckdns.org`.
3. Notez votre **token**, affiché en haut de la page. Gardez-le secret.

### 4.2 Garder l'IP à jour (IP publique dynamique)

**Option A, script + cron** sur le serveur Debian :

```bash
mkdir -p ~/duckdns && cd ~/duckdns
cat > duck.sh <<'EOF'
#!/bin/sh
echo url="https://www.duckdns.org/update?domains=MONSOUSDOMAINE&token=MONTOKEN&ip=" | curl -s -o ~/duckdns/duck.log -K -
EOF
chmod 700 duck.sh
./duck.sh && cat duck.log      # doit afficher OK
```

Remplacez `MONSOUSDOMAINE` par le nom seul (sans `.duckdns.org`) et `MONTOKEN` par votre token.
Ajoutez ensuite la tâche planifiée avec `crontab -e` :

```
*/5 * * * * ~/duckdns/duck.sh >/dev/null 2>&1
```

**Option B, un conteneur Docker** (à ajouter à n'importe quel compose) :

```yaml
services:
  duckdns:
    image: lscr.io/linuxserver/duckdns:latest
    container_name: duckdns
    restart: unless-stopped
    environment:
      - SUBDOMAINS=monjeu
      - TOKEN=MONTOKEN
      - TZ=Europe/Zurich
```

### 4.3 Rediriger les ports 80 et 443 sur la box

1. Donnez une **IP locale fixe** au serveur Debian (bail DHCP statique dans la box, par ex. `192.168.1.50`).
2. Dans l'interface de la box (Swisscom Internet-Box, Sunrise, Freebox, Livebox, Bbox…), menu *NAT / PAT*, *Redirection de ports* ou *Port forwarding* :

   | Service | Protocole | Port externe | IP interne | Port interne |
   |---|---|---|---|---|
   | HTTP  | TCP | 80  | 192.168.1.50 | 80  |
   | HTTPS | TCP | 443 | 192.168.1.50 | 443 |

3. Ces ports doivent être ceux **publiés par le conteneur NPM** (`80:80` et `443:443` dans son compose).
   **Ne redirigez jamais le port 81** (interface d'administration de NPM).
4. Si un pare-feu tourne sur le serveur (ufw…), autorisez 80 et 443 : `sudo ufw allow 80,443/tcp`.

**Vérifications :**

- `dig +short monjeu.duckdns.org` doit renvoyer votre IP publique (voir <https://ifconfig.me>).
- Si l'IP « WAN » affichée par la box diffère de votre IP publique (souvent une adresse en `100.64.x.x`), vous êtes derrière un **CGNAT** et la redirection de ports ne marchera pas.
  Demandez une IPv4 publique à votre opérateur, passez par un Cloudflare Tunnel, ou utilisez l'hébergement gratuit de la section 5.
- Testez depuis le réseau mobile (Wi-Fi coupé) : certaines box ne gèrent pas le « NAT loopback » depuis le réseau local.

---

## 5. Alternative : hébergement statique gratuit

Le jeu étant un simple fichier HTML, il n'a besoin d'aucun serveur.

### GitHub Pages

1. Créez un dépôt public, par ex. `pixel-heist`, et poussez-y `index.html` :
   ```bash
   git init
   git add index.html
   git commit -m "Pixel Heist"
   git branch -M main
   git remote add origin https://github.com/VOTRE_COMPTE/pixel-heist.git
   git push -u origin main
   ```
2. Sur GitHub : **Settings → Pages → Build and deployment → Source : Deploy from a branch**, branche `main`, dossier `/ (root)`, puis **Save**.
3. Au bout d'une minute environ, le jeu est en ligne sur `https://VOTRE_COMPTE.github.io/pixel-heist/`.
   Chaque `git push` le met à jour.

### Cloudflare Pages

1. Tableau de bord Cloudflare → **Workers & Pages → Create → Pages**.
2. Choisissez **Upload assets** et déposez un dossier qui contient `index.html`, ou **Connect to Git** pour relier le dépôt GitHub (pas de commande de build, dossier de sortie `/`).
3. Le jeu est publié sur `https://pixel-heist.pages.dev`. Vous pouvez y rattacher votre propre domaine.

En ligne de commande :

```bash
npx wrangler pages deploy . --project-name pixel-heist
```

---

## Réglages du jeu

Tous les paramètres (vitesses, portée et angle de vision, temps de détection, durées des gadgets, points) sont regroupés dans l'objet `CFG`, en haut du script de `index.html`.
Les niveaux sont des tableaux de chaînes dans `LEVELS` :

```
#  mur      .  sol       ,  ombre     T  statue
O  objet    S  départ    E  sortie    G  garde
r  sprint   j  brouilleur              l  leurre
```

Chaque `G` est associé, dans l'ordre de lecture (ligne par ligne), à une entrée de `guards`, qui donne ses waypoints `[x, y]` et son mode (`loop` ou `pingpong`).
Au chargement, une vérification signale dans la console tout niveau dont un objet, un gadget ou la sortie serait inaccessible.
