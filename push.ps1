
param([string]$Tag = "v1")

$Region = "ap-south-1"
$Account = (aws sts get-caller-identity --query Account --output text)
$Registry = "$Account.dkr.ecr.$Region.amazonaws.com"

# Authenticate Docker with ECR
aws ecr get-login-password --region $Region |
    docker login --username AWS --password-stdin $Registry

# Build and push all four microservices
foreach ($s in "users", "products", "orders", "frontend") {
    docker build --platform linux/amd64 -t "$Registry/minishop/${s}:$Tag" "./$s"
    docker push "$Registry/minishop/${s}:$Tag"
}
