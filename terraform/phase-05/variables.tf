variable "project_id" {
  type        = string
  description = "GCP project ID that hosts the gateway"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be 6-30 chars, lowercase letters, digits or hyphens, start with a letter."
  }
}

variable "region" {
  type        = string
  description = "Region for the cluster and its subnet"
  default     = "us-central1"
}

variable "cluster_name" {
  type        = string
  description = "GKE Autopilot cluster name, set by the brief"
  default     = "fintech-gateway-cluster"
}

variable "release_channel" {
  type        = string
  description = "GKE release channel"
  default     = "REGULAR"

  validation {
    condition     = contains(["RAPID", "REGULAR", "STABLE", "EXTENDED"], var.release_channel)
    error_message = "release_channel must be RAPID, REGULAR, STABLE or EXTENDED."
  }
}

variable "nodes_cidr" {
  type        = string
  description = "Primary subnet range, used by nodes"
  default     = "10.10.0.0/20"
}

variable "pods_cidr" {
  type        = string
  description = "Secondary range for Pods"
  default     = "10.20.0.0/16"
}

variable "services_cidr" {
  type        = string
  description = "Secondary range for Services"
  default     = "10.30.0.0/20"
}

variable "deletion_protection" {
  type        = bool
  description = "Blocks terraform destroy on the cluster. teardown.sh turns it off first."
  default     = true
}

variable "labels" {
  type        = map(string)
  description = "Labels applied to the cluster"
  default = {
    workload    = "fintech-gateway"
    environment = "lab"
    managed_by  = "terraform"
  }
}

variable "gateway_namespace" {
  type        = string
  description = "Kubernetes namespace the gateway runs in"
  default     = "fintech-gateway"
}

variable "gateway_service_account" {
  type        = string
  description = "Kubernetes service account the gateway runs as"
  default     = "transaction-gateway"
}

variable "gateway_secret_id" {
  type        = string
  description = "Secret Manager secret holding the gateway's API key"
  default     = "gateway-api-key"
}

variable "rate_limit_per_minute" {
  type        = number
  description = "Requests allowed per client IP per minute before Cloud Armor answers 429"
  default     = 100
}
