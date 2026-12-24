variable "name" { type = string }
variable "environment" { type = string }
variable "vpc_cidr" { type = string }
variable "public_subnet_cidrs" { type = list(string) }
variable "availability_zones" { type = list(string) }
variable "allowed_ssh_cidr" {
  type     = string
  default  = null
  nullable = true
}
