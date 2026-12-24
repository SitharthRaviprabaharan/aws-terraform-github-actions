output "public_ip" {
  description = "Elastic IP of the Nginx instance."
  value       = module.compute.public_ip
}

output "vpc_id" {
  description = "ID of the application VPC."
  value       = module.network.vpc_id
}

output "security_group_id" {
  description = "ID of the web security group."
  value       = module.network.web_security_group_id
}

output "website_url" {
  description = "HTTP URL served by Nginx."
  value       = "http://${module.compute.public_ip}"
}

output "s3_bucket_name" {
  description = "Versioned, encrypted private application bucket."
  value       = aws_s3_bucket.app.id
}

output "instance_id" {
  description = "Web server EC2 instance ID."
  value       = module.compute.instance_id
}

output "iam_role_name" {
  description = "IAM role attached to the EC2 instance profile."
  value       = module.compute.iam_role_name
}
