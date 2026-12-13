
param(
    [Parameter(Mandatory)]
    [string]$Tag
)

$ok = aws ecr describe-images `
    --repository-name minishop/users `
    --image-ids imageTag=$Tag `
    --region ap-south-1 2>$null

if ($LASTEXITCODE -ne 0) {
    Write-Host "Tag $Tag not found in ECR."
    exit 1
}

terraform -chdir=terraform apply -var="image_tag=$Tag"

if ($LASTEXITCODE -ne 0) {
    Write-Host "Rollback failed."
    exit 1
}

Write-Host "Rollback completed successfully!"
