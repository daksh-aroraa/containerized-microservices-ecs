output "vpc_id" { value = module.vpc.vpc_id }
output "ecr_urls" { value = { for k, r in aws_ecr_repository.svc : k => r.repository_url } }

output "app_url" {
  description = "Public URL of the Mini Shop application"
  value       = "http://${aws_lb.app.dns_name}"
}