-- BigQuery DDL for AI Agent Analytics
-- Location: asia-northeast1
-- Retention: 180 days (default for PoC)

-- Create analytics dataset
CREATE SCHEMA IF NOT EXISTS `analytics` 
OPTIONS(
  location="asia-northeast1",
  description="AI Agent conversation and action logs"
);

-- Conversation events table
-- Stores all user-assistant interactions with metadata
CREATE TABLE IF NOT EXISTS `analytics.conversation_events` (
  ts TIMESTAMP NOT NULL OPTIONS(description="Event timestamp"),
  session_id STRING NOT NULL OPTIONS(description="Unique session identifier"),
  user_id STRING OPTIONS(description="Authenticated user ID (null for anonymous)"),
  role STRING NOT NULL OPTIONS(description="Message role: user|assistant|system"),
  text STRING OPTIONS(description="Message text (DLP-redacted)"),
  intent STRING OPTIONS(description="Classified intent (e.g., lost_theft, credit_limit)"),
  agent STRING OPTIONS(description="Handling agent name"),
  latency_ms INT64 OPTIONS(description="Response latency in milliseconds"),
  model_version STRING OPTIONS(description="LLM model version used"),
  tokens_prompt INT64 OPTIONS(description="Input token count"),
  tokens_output INT64 OPTIONS(description="Output token count"),
  redaction_flags ARRAY<STRING> OPTIONS(description="List of redacted InfoTypes"),
  error_code STRING OPTIONS(description="Error code if failed")
) 
PARTITION BY DATE(ts)
CLUSTER BY session_id, agent
OPTIONS(
  description="All conversation events with DLP-redacted content",
  require_partition_filter=false
);

-- Agent actions table
-- Stores tool invocations and external API calls
CREATE TABLE IF NOT EXISTS `analytics.agent_actions` (
  ts TIMESTAMP NOT NULL OPTIONS(description="Action timestamp"),
  session_id STRING NOT NULL OPTIONS(description="Unique session identifier"),
  agent STRING NOT NULL OPTIONS(description="Agent name"),
  action_name STRING NOT NULL OPTIONS(description="Tool/action name (e.g., freeze_card)"),
  request STRING OPTIONS(description="Request payload (DLP-redacted)"),
  response STRING OPTIONS(description="Response payload (DLP-redacted)"),
  status STRING NOT NULL OPTIONS(description="Status: success|error|pending")
)
PARTITION BY DATE(ts)
CLUSTER BY session_id, agent
OPTIONS(
  description="Agent tool invocations and API calls",
  require_partition_filter=false
);

-- Conversation summary table (optional, for future VOC analysis)
CREATE TABLE IF NOT EXISTS `analytics.conversation_summary` (
  session_id STRING NOT NULL OPTIONS(description="Unique session identifier"),
  user_id STRING OPTIONS(description="Authenticated user ID"),
  created_at TIMESTAMP NOT NULL OPTIONS(description="Session start time"),
  completed_at TIMESTAMP OPTIONS(description="Session end time"),
  intent STRING OPTIONS(description="Primary intent"),
  agent STRING OPTIONS(description="Primary handling agent"),
  turn_count INT64 OPTIONS(description="Number of conversation turns"),
  resolved BOOL OPTIONS(description="Whether issue was resolved"),
  handoff_to_human BOOL OPTIONS(description="Whether handed off to human"),
  summary STRING OPTIONS(description="Auto-generated summary"),
  satisfaction_score FLOAT64 OPTIONS(description="User satisfaction score (0-1)")
)
PARTITION BY DATE(created_at)
CLUSTER BY intent, agent
OPTIONS(
  description="Session-level summaries for VOC analysis"
);

-- Feedback table
CREATE TABLE IF NOT EXISTS `analytics.feedback` (
  ts TIMESTAMP NOT NULL OPTIONS(description="Feedback timestamp"),
  session_id STRING NOT NULL OPTIONS(description="Session identifier"),
  user_id STRING OPTIONS(description="User identifier"),
  rating STRING OPTIONS(description="thumbs_up|thumbs_down|numeric"),
  score FLOAT64 OPTIONS(description="Numeric score if applicable"),
  comment STRING OPTIONS(description="User comment (DLP-redacted)"),
  sentiment FLOAT64 OPTIONS(description="Sentiment score (-1 to 1)")
)
PARTITION BY DATE(ts)
CLUSTER BY session_id
OPTIONS(
  description="User feedback on conversations"
);

-- Grant read access to analytics viewers (adjust as needed)
-- GRANT `roles/bigquery.dataViewer` ON SCHEMA `analytics` TO "group:analytics-viewers@example.com";


