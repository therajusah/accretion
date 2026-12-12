#!/usr/bin/env bash
# Build the images on this machine, copy them to the EC2 host, migrate, and restart.
# Usage: deploy/ec2/deploy.sh ubuntu@<ec2-ip> ~/path/key.pem
set -Eeuo pipefail
host=${1:?Usage: deploy.sh ubuntu@<ec2-ip> <key.pem>}
key=${2:?Usage: deploy.sh ubuntu@<ec2-ip> <key.pem>}
repo=$(cd "$(dirname "$0")/../.." && pwd)
frontend_url=${FRONTEND_URL:-https://accretion.devraju.in}
api_url=${API_URL:-https://api.accretion.devraju.in}

remote() { ssh -i "$key" -o StrictHostKeyChecking=accept-new "$host" "$@"; }

remote 'test -s /opt/accretion/runtime.env' || { echo 'Run setup-server.sh on the host first'; exit 1; }

docker buildx build --platform linux/amd64 -t accretion-api:latest --load "$repo"
docker buildx build --platform linux/amd64 -t accretion-web:latest --load \
    --build-arg NEXT_PUBLIC_API_URL="$api_url" --build-arg NEXT_PUBLIC_BASE_URL="$frontend_url" \
    "$repo/frontend"
images=(accretion-api:latest accretion-web:latest)
# MinIO never changes between deploys; build and ship it only once.
if ! remote 'sudo docker image inspect accretion-minio:latest >/dev/null 2>&1'; then
    docker buildx build --platform linux/amd64 -t accretion-minio:latest --load \
        -f "$repo/deploy/minio.Dockerfile" "$repo/deploy"
    images+=(accretion-minio:latest)
fi

docker save "${images[@]}" | gzip -1 | remote 'gunzip | sudo docker load'
scp -i "$key" "$repo/deploy/ec2/compose.yaml" "$repo/deploy/ec2/Caddyfile" "$host:/tmp/"

# compose run reads stdin; </dev/null keeps it from eating the rest of this script.
remote 'bash -s' <<'EOF'
set -Eeuo pipefail
cd /opt/accretion
sudo install -m 644 /tmp/compose.yaml /tmp/Caddyfile ./
sudo docker compose up -d --wait minio redis
sudo docker compose run --rm -T api alembic upgrade head </dev/null
# Create the private bucket on first deploy.
sudo docker compose run --rm -T api python -c '
import os, boto3
c = boto3.client("s3", endpoint_url=os.environ["MINIO_ENDPOINT"], region_name="us-east-1",
    aws_access_key_id=os.environ["MINIO_ACCESS_KEY"], aws_secret_access_key=os.environ["MINIO_SECRET_KEY"])
b = os.environ["STORAGE_BUCKET"]
if b not in [x["Name"] for x in c.list_buckets()["Buckets"]]:
    c.create_bucket(Bucket=b)
    print("Created bucket", b)
' </dev/null
sudo docker compose up -d --remove-orphans
sudo docker image prune -f >/dev/null
sudo docker compose ps
EOF
echo "Deployed. Check https://${api_url#https://}/health/ready and $frontend_url"
