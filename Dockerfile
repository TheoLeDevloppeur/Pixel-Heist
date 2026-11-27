# Pixel Heist — image statique servie par Nginx
FROM nginx:alpine

# Configuration Nginx (gzip + cache)
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Le jeu tient dans un seul fichier
COPY index.html /usr/share/nginx/html/index.html

EXPOSE 80

# Vérifie que Nginx répond (wget est fourni par busybox dans l'image alpine)
HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -q --spider http://127.0.0.1/ || exit 1
