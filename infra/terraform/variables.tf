# GCP Project Configuration
variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "asia-northeast1"
}

variable "environment" {
  description = "Environment name (dev/stg/prd)"
  type        = string
  default     = "dev"
}

# Naming
variable "prefix" {
  description = "Resource name prefix (e.g., ccai)"
  type        = string
  default     = "ccai"
}

# BigQuery
variable "bq_dataset_location" {
  description = "BigQuery dataset location"
  type        = string
  default     = "asia-northeast1"
}

variable "bq_retention_days" {
  description = "BigQuery table retention days"
  type        = number
  default     = 180
}

# Firestore
variable "firestore_location" {
  description = "Firestore location"
  type        = string
  default     = "asia-northeast1"
}

# Cloud Run
variable "cloud_run_min_instances" {
  description = "Minimum number of Cloud Run instances"
  type        = number
  default     = 0
}

variable "cloud_run_max_instances" {
  description = "Maximum number of Cloud Run instances"
  type        = number
  default     = 10
}

# Vertex AI
variable "vertex_model_router" {
  description = "Vertex AI model for router"
  type        = string
  default     = "gemini-2.5-flash"
}

variable "vertex_model_agent" {
  description = "Vertex AI model for agents"
  type        = string
  default     = "gemini-2.5-pro"
}

# reCAPTCHA
variable "recaptcha_site_key" {
  description = "reCAPTCHA Enterprise site key"
  type        = string
  default     = ""
}

# Cloud Armor
variable "enable_cloud_armor" {
  description = "Enable Cloud Armor WAF"
  type        = bool
  default     = true
}

# DLP
variable "dlp_enabled" {
  description = "Enable Cloud DLP"
  type        = bool
  default     = true
}

variable "dlp_info_types" {
  description = "List of DLP InfoTypes to detect"
  type        = list(string)
  default = [
    "CREDIT_CARD_NUMBER",
    "PERSON_NAME",
    "EMAIL_ADDRESS",
    "PHONE_NUMBER",
    "JAPAN_NATIONAL_ID"
  ]
}

# Monitoring
variable "notification_email" {
  description = "Email for monitoring notifications"
  type        = string
  default     = ""
}

# Billing
variable "budget_amount" {
  description = "Monthly budget amount (USD)"
  type        = number
  default     = 1000
}


