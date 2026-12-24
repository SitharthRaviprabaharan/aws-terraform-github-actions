data "aws_availability_zones" "available" {
  state = "available"
}

module "network" {
  source              = "./modules/network"
  name                = var.project_name
  environment         = var.environment
  vpc_cidr            = var.vpc_cidr
  public_subnet_cidrs = var.public_subnet_cidrs
  availability_zones  = slice(data.aws_availability_zones.available.names, 0, 2)
  allowed_ssh_cidr    = var.allowed_ssh_cidr
}

module "compute" {
  source            = "./modules/compute"
  name              = var.project_name
  environment       = var.environment
  ami_id            = var.ami_id
  subnet_id         = module.network.public_subnet_ids[0]
  security_group_id = module.network.web_security_group_id
  instance_type     = var.instance_type
  s3_bucket_arn     = aws_s3_bucket.app.arn
}

resource "aws_s3_bucket" "app" {
  bucket        = var.state_bucket_name
  force_destroy = false
}

resource "aws_s3_bucket_versioning" "app" {
  bucket = aws_s3_bucket.app.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  bucket = aws_s3_bucket.app.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "app" {
  bucket                  = aws_s3_bucket.app.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
