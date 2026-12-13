# Mini Shop: Microservices on AWS ECS Fargate

A containerized e-commerce application consisting of Users, Products, Orders, and Frontend services, deployed on AWS using Docker, Amazon ECS Fargate, and Terraform.

## Architecture

```mermaid
flowchart LR
    User[User / Browser] --> ALB

    subgraph VPC["Amazon VPC"]
        subgraph Public["Public Subnets - 2 AZs"]
            ALB[Application Load Balancer :80]
            NAT[NAT Gateway]
        end

        subgraph Private["Private Subnets - 2 AZs"]
            FE[Frontend - Nginx]
            US[Users - Flask]
            PR[Products - Flask]
            OR[Orders - Flask]
        end
    end

    ALB -->|/| FE
    ALB -->|/users and /users/*| US
    ALB -->|/products and /products/*| PR
    ALB -->|/orders and /orders/*| OR

    OR -->|Service Connect| US
    OR -->|Service Connect| PR

    US --> DDB1[(DynamoDB Users)]
    PR --> DDB2[(DynamoDB Products)]
    OR --> DDB3[(DynamoDB Orders)]

    ECR[Amazon ECR] -.->|Container Images| FE
    ECR -.->|Container Images| US
    ECR -.->|Container Images| PR
    ECR -.->|Container Images| OR
```

## AWS Services

- **Amazon VPC:** Custom network with public and private subnets across two Availability Zones.
- **Application Load Balancer:** Routes incoming HTTP traffic using path-based routing.
- **Amazon ECS Fargate:** Runs the four containerized application services without managing EC2 instances.
- **Amazon ECR:** Stores Docker images for each microservice.
- **ECS Service Connect:** Enables internal communication between backend services.
- **Amazon DynamoDB:** Stores users, products, and orders in separate tables.
- **AWS IAM:** Uses task execution and application task roles with scoped permissions.
- **Amazon CloudWatch:** Centralized application logs, alarms, and dashboard.
- **Amazon SNS:** Sends monitoring notifications through email subscriptions.
- **Application Auto Scaling:** Configures ECS service scaling based on CPU utilization.
- **Amazon S3:** Stores Terraform remote state with state locking.

## Deploy

### Prerequisites

- AWS CLI configured with appropriate permissions.
- Docker Desktop.
- Terraform.
- PowerShell.
- An AWS account.

### Initial infrastructure setup (First deployment)

The initial deployment requires creating the ECR repositories before pushing Docker images. ECS needs the images to be available in ECR before it can start the application containers.

**Step 1: Prepare Terraform**

Ensure the S3 bucket configured as the Terraform remote state backend already exists.

Configure local Terraform variables using `terraform/terraform.tfvars.example` as a reference. Keep sensitive values in the local `terraform.tfvars` file and do not commit it to Git.

Initialize Terraform:

```powershell
terraform -chdir=terraform init
```

**Step 2: Create ECR repositories**

```powershell
terraform -chdir=terraform apply -target=aws_ecr_repository.svc
```

This creates the four ECR repositories:

- `minishop/users`
- `minishop/products`
- `minishop/orders`
- `minishop/frontend`

**Step 3: Build and push Docker images**

```powershell
.\push.ps1 v1
```

This script authenticates Docker with ECR, builds all four service images, tags them with the specified version, and pushes them to their respective repositories.

**Step 4: Deploy the remaining infrastructure**

```powershell
terraform -chdir=terraform apply -var="image_tag=v1"
```

This creates the remaining AWS infrastructure, including the VPC, ECS cluster, Fargate services, Application Load Balancer, DynamoDB tables, IAM roles, monitoring, and scaling configuration.

Terraform uses the specified image tag in the ECS task definitions.

After deployment, retrieve the application URL through the Terraform output or AWS CLI.

**Note:** If the ECR repositories already exist, the targeted ECR creation step can be skipped. The S3 backend bucket must exist before Terraform initialization.

### Subsequent deployments

For future application releases, use the deployment script:

```powershell
.\deploy.ps1 v2
```

The deployment script:

- Builds Docker images for all four services.
- Pushes the images to Amazon ECR using the specified tag.
- Applies Terraform changes with the specified image tag.
- Updates ECS task definitions and services to use the new images.

The deployment script combines image publishing and Terraform deployment into one command.

## Release and Rollback

### Release

To deploy a new application version:

```powershell
.\deploy.ps1 v2
```

Use a new image tag for each release to distinguish application versions.

### Rollback

To redeploy an earlier application version:

```powershell
.\rollback.ps1 v1
```

The rollback script is intended to switch the ECS services back to an earlier image version.

Before running it:

- Ensure the requested image tag exists in all four ECR repositories.
- Verify that the rollback script references the correct repositories and Terraform configuration.
- Ensure the selected image version is known to be working.

Rollback works by reusing previously pushed Docker images rather than rebuilding the application.

**Note:** Verify the rollback script implementation before relying on it. A rollback requires the requested image version to be available in every repository.

## Security

- No real AWS access keys are hardcoded in application code.
- The `AWS_ACCESS_KEY_ID: local` and `AWS_SECRET_ACCESS_KEY: local` values in Docker Compose are dummy local-development credentials, not production AWS credentials.
- ECS tasks run in private subnets without public IP addresses.
- Application traffic reaches ECS tasks through the Application Load Balancer.
- Backend services have separate IAM task roles.
- DynamoDB permissions are scoped to the resources each backend service needs.
- ECS task execution roles handle image-pull and logging operations.
- Sensitive Terraform variable files and state files are excluded from Git using `.gitignore`.

## Monitoring and Scaling

- CloudWatch Logs collect application logs from ECS services.
- A CloudWatch dashboard provides infrastructure monitoring.
- CloudWatch alarms monitor unhealthy ALB targets and ALB HTTP 5xx errors.
- SNS delivers email notifications for configured alarms.
- ECS Service Auto Scaling uses target tracking based on CPU utilization.

**Scaling configuration:**

- Minimum desired tasks: 1 per service.
- Maximum desired tasks: 3 per service.
- Target CPU utilization: 70%.

## Cost and Cleanup

The infrastructure uses a single NAT Gateway to reduce networking costs compared with deploying one NAT Gateway per Availability Zone.

Running resources such as NAT Gateway, Application Load Balancer, Fargate tasks, CloudWatch, and data transfer can incur AWS charges.

Before deleting the infrastructure:

1. Check that you no longer need the deployed application.
2. Review Terraform resources and remote state.
3. Back up any data you want to retain.

To remove Terraform-managed infrastructure:

```powershell
terraform -chdir=terraform destroy
```

Review the Terraform destruction plan carefully before confirming.

Note: Terraform-managed ECR repositories may contain images that prevent deletion unless the repository deletion configuration allows it. Verify the cleanup result in AWS.

## Design Trade-offs

- **Single NAT Gateway:** Reduces cost but introduces an Availability Zone dependency for outbound internet access.
- **HTTP instead of HTTPS:** The ALB currently uses HTTP on port 80. HTTPS would require a domain and an SSL/TLS certificate.
- **Fargate instead of EC2:** Reduces server-management overhead, with less control over the underlying compute infrastructure.
- **DynamoDB:** Provides managed, serverless NoSQL storage without requiring database server administration.
- **Separate microservices:** Allows individual services to be built, containerized, and deployed independently.
- **Terraform:** Makes infrastructure configuration repeatable and easier to maintain.

## CI Pipeline

GitHub Actions runs automatically on pushes and pull requests.

The current CI workflow:

1. Checks out the repository.
2. Sets up Terraform.
3. Checks Terraform formatting.
4. Initializes Terraform without the remote backend.
5. Validates Terraform configuration.
6. Builds Docker images for all four services.

Workflow location:

```text
.github/workflows/ci.yml
```

CI currently validates configuration and builds images. It does not push images to ECR or deploy infrastructure to AWS. AWS deployment is performed separately using the PowerShell deployment script.

## Project Structure

```text
Containerized Microservices on Amazon ECS/
│
├── users/
├── products/
├── orders/
├── frontend/
│
├── terraform/
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── ecs.tf
│   ├── scaling.tf
│   ├── monitoring.tf
│   └── terraform.tfvars.example
│
├── .github/
│   └── workflows/
│       └── ci.yml
│
├── docker-compose.yml
├── push.ps1
├── deploy.ps1
├── rollback.ps1
├── .gitignore
└── README.md
```

## Viva Preparation

| Question | Short answer |
|---|---|
| Why Fargate instead of EC2? | Fargate removes the need to provision and manage container-host servers. |
| Why private subnets? | ECS tasks are not directly exposed to the internet; external application traffic comes through the ALB. |
| What is the disadvantage of one NAT Gateway? | It creates an Availability Zone dependency for outbound connectivity. |
| Why DynamoDB? | It is a managed NoSQL database that does not require database-server administration. |
| How does rollback work? | An earlier container image tag can be redeployed through the rollback script, provided it exists in all repositories. |
| What is ECS Service Connect? | It provides managed service-to-service communication within ECS. |
| Why Terraform state in S3? | It provides remote state storage and supports state locking. |
| What is the difference between CI and CD here? | CI validates Terraform and builds images; deployment is currently performed separately using scripts. |
| What is an IAM task role? | It grants permissions to the application running inside an ECS task. |
| What is an execution role? | It allows ECS to perform tasks such as pulling images from ECR and publishing logs. |

---

**Project:** Mini Shop — Containerized Microservices on AWS ECS Fargate  
**AWS Region:** Asia Pacific (Mumbai) — `ap-south-1`