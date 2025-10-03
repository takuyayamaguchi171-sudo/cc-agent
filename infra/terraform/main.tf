# Main Terraform configuration for AI Agent PoC

locals {
  service_name = "${var.prefix}-${var.environment}"
  
  required_apis = [
    "run.googleapis.com",                      # Cloud Run
    "aiplatform.googleapis.com",               # Vertex AI
    "bigquery.googleapis.com",                 # BigQuery
    "pubsub.googleapis.com",                   # Pub/Sub
    "dataflow.googleapis.com",                 # Dataflow
    "dlp.googleapis.com",                      # Cloud DLP
    "identitytoolkit.googleapis.com",          # Identity Platform
    "recaptchaenterprise.googleapis.com",      # reCAPTCHA Enterprise
    "compute.googleapis.com",                  # Cloud Armor
    "secretmanager.googleapis.com",            # Secret Manager
    "firestore.googleapis.com",                # Firestore
    "logging.googleapis.com",                  # Cloud Logging
    "monitoring.googleapis.com",               # Cloud Monitoring
    "cloudscheduler.googleapis.com",           # Cloud Scheduler (for periodic tasks)
  ]
}

# Enable required APIs
resource "google_project_service" "required_apis" {
  for_each = toset(local.required_apis)
  
  service            = each.value
  disable_on_destroy = false
}

# Service Accounts
module "service_accounts" {
  source = "./modules/service_accounts"
  
  project_id = var.project_id
  prefix     = local.service_name
  
  depends_on = [google_project_service.required_apis]
}

# Pub/Sub
module "pubsub" {
  source = "./modules/pubsub"
  
  project_id = var.project_id
  prefix     = local.service_name
  
  depends_on = [google_project_service.required_apis]
}

# BigQuery
module "bigquery" {
  source = "./modules/bigquery"
  
  project_id      = var.project_id
  dataset_id      = "analytics"
  location        = var.bq_dataset_location
  retention_days  = var.bq_retention_days
  
  depends_on = [google_project_service.required_apis]
}

# Cloud DLP
module "dlp" {
  source = "./modules/dlp"
  
  project_id   = var.project_id
  prefix       = local.service_name
  enabled      = var.dlp_enabled
  info_types   = var.dlp_info_types
  
  depends_on = [google_project_service.required_apis]
}

# Identity Platform
module "identity_platform" {
  source = "./modules/identity_platform"
  
  project_id = var.project_id
  environment = var.environment
  
  depends_on = [google_project_service.required_apis]
}

# reCAPTCHA Enterprise
module "recaptcha" {
  source = "./modules/recaptcha"
  
  project_id = var.project_id
  prefix     = local.service_name
  site_key   = var.recaptcha_site_key
  
  depends_on = [google_project_service.required_apis]
}

# Cloud Armor
module "armor" {
  source = "./modules/armor"
  
  project_id = var.project_id
  prefix     = local.service_name
  enabled    = var.enable_cloud_armor
  
  depends_on = [google_project_service.required_apis]
}

# Cloud Run Services
module "cloud_run" {
  source = "./modules/run"
  
  project_id         = var.project_id
  region             = var.region
  prefix             = local.service_name
  min_instances      = var.cloud_run_min_instances
  max_instances      = var.cloud_run_max_instances
  
  service_accounts   = module.service_accounts.service_accounts
  
  depends_on = [
    google_project_service.required_apis,
    module.service_accounts
  ]
}

# Dataflow (Pub/Sub to BigQuery)
module "dataflow" {
  source = "./modules/dataflow"
  
  project_id         = var.project_id
  region             = var.region
  prefix             = local.service_name
  
  pubsub_topics      = module.pubsub.topics
  bigquery_tables    = module.bigquery.tables
  
  depends_on = [
    google_project_service.required_apis,
    module.pubsub,
    module.bigquery
  ]
}

# Monitoring & Alerting
module "monitoring" {
  source = "./modules/monitoring"
  
  project_id         = var.project_id
  prefix             = local.service_name
  notification_email = var.notification_email
  
  cloud_run_services = module.cloud_run.services
  
  depends_on = [
    google_project_service.required_apis,
    module.cloud_run
  ]
}

# Budget Alerts
module "billing" {
  source = "./modules/billing"
  
  project_id     = var.project_id
  budget_amount  = var.budget_amount
  
  depends_on = [google_project_service.required_apis]
}

# Firestore (for sessions)
resource "google_firestore_database" "default" {
  project     = var.project_id
  name        = "(default)"
  location_id = var.firestore_location
  type        = "FIRESTORE_NATIVE"
  
  depends_on = [google_project_service.required_apis]
}

# Storage bucket for routing policies
resource "google_storage_bucket" "config" {
  name          = "${local.service_name}-config"
  location      = var.region
  force_destroy = false
  
  uniform_bucket_level_access = true
  
  versioning {
    enabled = true
  }
  
  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      num_newer_versions = 5
    }
  }
  
  depends_on = [google_project_service.required_apis]
}

# Upload initial routing policy
resource "google_storage_bucket_object" "routing_policy" {
  name   = "routing.yaml"
  bucket = google_storage_bucket.config.name
  source = "../../shared/config/routing.yaml"
}


