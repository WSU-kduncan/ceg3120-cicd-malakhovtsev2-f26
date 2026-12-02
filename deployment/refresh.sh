#!/bin/bash
# refresh.sh - replaces the running website container with one from the newest `latest` image on DockerHub.
set -e

IMAGE="malakhovtsev/ceg3120-cicd:latest"
CONTAINER="website"

echo "[$(date)] Stopping and removing old container: $CONTAINER"
docker stop "$CONTAINER" 2>/dev/null || true
docker rm "$CONTAINER" 2>/dev/null || true

echo "[$(date)] Pulling $IMAGE"
docker pull "$IMAGE"

echo "[$(date)] Starting new container: $CONTAINER"
docker run -d --name "$CONTAINER" --restart unless-stopped -p 80:80 "$IMAGE"

echo "[$(date)] Done"