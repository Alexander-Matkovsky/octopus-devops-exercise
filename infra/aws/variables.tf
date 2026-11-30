variable "region" {
  description = "AWS region (il-central-1 / Tel Aviv also works once the region is enabled on the account)"
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Name suffix for the resources"
  type        = string
  default     = "demo"
}

variable "instance_type" {
  description = "EC2 size: 2 GB RAM fits MongoDB + 2 Node.js replicas + nginx"
  type        = string
  default     = "t3.small"
}

variable "repo_url" {
  description = "Git URL of this repository; the VM clones it and runs scripts/provision.sh"
  type        = string
}

variable "git_ref" {
  description = "Commit SHA, branch or tag to deploy (CI passes the commit it just tested)"
  type        = string
  default     = "main"
}

variable "app_image" {
  description = "Prebuilt app image to deploy (CI passes the GHCR tag); empty = build on the VM"
  type        = string
  default     = ""
}

variable "allowed_http_cidr" {
  description = "Who may reach the load balancer on port 80"
  type        = string
  default     = "0.0.0.0/0"
}
