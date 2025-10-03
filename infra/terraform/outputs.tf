# Terraform Outputs

output "project_id" {
  description = "GCP Project ID"
  value       = var.project_id
}

output "region" {
  description = "GCP Region"
  value       = var.region
}

output "environment" {
  description = "Environment"
  value       = var.environment
}

# Service Accounts
output "service_accounts" {
  description = "Service account emails"
  value       = module.service_accounts.service_accounts
  sensitive   = false
}

# Pub/Sub
output "pubsub_topics" {
  description = "Pub/Sub topic names"
  value       = module.pubsub.topics
}

output "pubsub_subscriptions" {
  description = "Pub/Sub subscription names"
  value       = module.pubsub.subscriptions
}

# BigQuery
output "bigquery_dataset" {
  description = "BigQuery dataset ID"
  value       = module.bigquery.dataset_id
}

output "bigquery_tables" {
  description = "BigQuery table IDs"
  value       = module.bigquery.tables
}

# Cloud Run
output "cloud_run_urls" {
  description = "Cloud Run service URLs"
  value       = module.cloud_run.service_urls
  sensitive   = false
}

# DLP
output "dlp_inspect_template" {
  description = "DLP Inspect template ID"
  value       = module.dlp.inspect_template_id
}

output "dlp_deidentify_template" {
  description = "DLP DeIdentify template ID"
  value       = module.dlp.deidentify_template_id
}

# Config Bucket
output "config_bucket" {
  description = "Config bucket name"
  value       = google_storage_bucket.config.name
}

# Identity Platform
output "identity_platform_config" {
  description = "Identity Platform configuration"
  value = {
    project_id = var.project_id
    auth_domain = "${var.project_id}.firebaseapp.com"
  }
}

# Monitoring
output "monitoring_dashboard_url" {
  description = "Cloud Monitoring dashboard URL"
  value       = module.monitoring.dashboard_url
}


