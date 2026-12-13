
param(
    [Parameter(Mandatory)]
    [string]$Tag
)

./push.ps1 $Tag

if ($LASTEXITCODE -ne 0) {
    Write-Host "Image push failed. Deployment stopped."
    exit 1
}

terraform -chdir=terraform apply -var="image_tag=$Tag"

if ($LASTEXITCODE -ne 0) {
    Write-Host "Terraform deployment failed."
    exit 1
}

Write-Host "Deployment completed successfully!"
