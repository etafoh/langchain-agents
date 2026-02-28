#!/usr/bin/env bash
set -euo pipefail

# ─── Configuration ────────────────────────────────────────────────────────────
# Fill in these values before running
DOCKERHUB_USERNAME="etafoh"    # e.g. "etafoh"
AWS_REGION="us-east-1"            # e.g. "us-east-1"
CLUSTER_NAME="langchain-agent"          # must match cluster/eksctl-config.yaml
IMAGE_TAG="latest"
IMAGE="${DOCKERHUB_USERNAME}/langchain-agents:${IMAGE_TAG}"

# ─── Validation ───────────────────────────────────────────────────────────────
if [[ -z "$DOCKERHUB_USERNAME" || -z "$AWS_REGION" || -z "$CLUSTER_NAME" ]]; then
  echo "ERROR: Set DOCKERHUB_USERNAME, AWS_REGION, and CLUSTER_NAME at the top of this script."
  exit 1
fi

# ─── 1. Create EKS cluster ────────────────────────────────────────────────────
echo "==> Creating EKS cluster (this takes ~15 minutes)..."
eksctl create cluster -f cluster/eksctl-config.yaml

# ─── 2. Build & push Docker image ─────────────────────────────────────────────
echo "==> Building Docker image..."
docker build -t "${IMAGE}" .

echo "==> Pushing image to Docker Hub..."
docker push "${IMAGE}"

# ─── 3. Install AWS Load Balancer Controller ──────────────────────────────────
echo "==> Installing AWS Load Balancer Controller..."
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Download IAM policy for the controller
curl -fsSL \
  https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v2.8.1/docs/install/iam_policy.json \
  -o /tmp/alb-iam-policy.json

# Create IAM policy (ignore error if it already exists)
aws iam create-policy \
  --policy-name AWSLoadBalancerControllerIAMPolicy \
  --policy-document file:///tmp/alb-iam-policy.json 2>/dev/null || true

# Create service account with IRSA
eksctl create iamserviceaccount \
  --cluster="${CLUSTER_NAME}" \
  --namespace=kube-system \
  --name=aws-load-balancer-controller \
  --attach-policy-arn="arn:aws:iam::${AWS_ACCOUNT_ID}:policy/AWSLoadBalancerControllerIAMPolicy" \
  --approve \
  --region="${AWS_REGION}"

# Install via Helm
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName="${CLUSTER_NAME}" \
  --set serviceAccount.create=false \
  --set serviceAccount.name=aws-load-balancer-controller

# ─── 4. Create Docker Hub pull secret ─────────────────────────────────────────
echo "==> Creating Docker Hub pull secret..."
echo "Enter your Docker Hub password or access token:"
read -rs DOCKERHUB_PASSWORD
kubectl create secret docker-registry dockerhub-credentials \
  --docker-username="${DOCKERHUB_USERNAME}" \
  --docker-password="${DOCKERHUB_PASSWORD}" \
  --namespace=langchain-agents \
  --dry-run=client -o yaml | kubectl apply -f -

# ─── 5. Apply Kubernetes manifests ────────────────────────────────────────────
echo "==> Applying Kubernetes manifests..."
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/secret.yaml
kubectl apply -f k8s/dockerhub-secret.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/ingress.yaml

echo ""
echo "==> Done! Waiting for the ALB to be provisioned..."
kubectl get ingress -n langchain-agents --watch
