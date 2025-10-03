-- Evaluation views for router accuracy and agent performance

-- Router intent classification accuracy view
-- Requires ground truth labels (manual annotation)
CREATE OR REPLACE VIEW `analytics.router_accuracy` AS
WITH predictions AS (
  SELECT
    session_id,
    ts,
    intent AS predicted_intent,
    model_version,
    -- Extract confidence from metadata if available
    CAST(NULL AS FLOAT64) AS confidence
  FROM `analytics.conversation_events`
  WHERE role = 'system'
    AND intent IS NOT NULL
),
ground_truth AS (
  -- This should be populated from manual annotation process
  -- For now, placeholder structure
  SELECT
    session_id,
    intent AS true_intent
  FROM `analytics.conversation_summary`
  WHERE intent IS NOT NULL
)
SELECT
  p.ts,
  p.session_id,
  p.predicted_intent,
  g.true_intent,
  p.model_version,
  p.confidence,
  CASE 
    WHEN p.predicted_intent = g.true_intent THEN 'correct'
    ELSE 'incorrect'
  END AS classification_result
FROM predictions p
LEFT JOIN ground_truth g USING (session_id)
WHERE g.true_intent IS NOT NULL;

-- Routing performance metrics (daily)
CREATE OR REPLACE VIEW `analytics.router_metrics_daily` AS
SELECT
  DATE(ts) AS date,
  model_version,
  COUNT(*) AS total_predictions,
  COUNTIF(classification_result = 'correct') AS correct_predictions,
  SAFE_DIVIDE(
    COUNTIF(classification_result = 'correct'),
    COUNT(*)
  ) AS accuracy,
  AVG(confidence) AS avg_confidence,
  APPROX_QUANTILES(confidence, 100)[OFFSET(95)] AS p95_confidence
FROM `analytics.router_accuracy`
GROUP BY date, model_version
ORDER BY date DESC;

-- Agent performance view
CREATE OR REPLACE VIEW `analytics.agent_performance` AS
SELECT
  agent,
  DATE(created_at) AS date,
  COUNT(DISTINCT session_id) AS total_sessions,
  COUNTIF(resolved) AS resolved_sessions,
  SAFE_DIVIDE(COUNTIF(resolved), COUNT(DISTINCT session_id)) AS resolution_rate,
  COUNTIF(handoff_to_human) AS handoff_count,
  SAFE_DIVIDE(COUNTIF(handoff_to_human), COUNT(DISTINCT session_id)) AS handoff_rate,
  AVG(turn_count) AS avg_turns,
  AVG(satisfaction_score) AS avg_satisfaction
FROM `analytics.conversation_summary`
WHERE agent IS NOT NULL
GROUP BY agent, date
ORDER BY date DESC, agent;

-- Latency analysis view
CREATE OR REPLACE VIEW `analytics.latency_metrics` AS
SELECT
  agent,
  DATE(ts) AS date,
  COUNT(*) AS response_count,
  AVG(latency_ms) AS avg_latency_ms,
  APPROX_QUANTILES(latency_ms, 100)[OFFSET(50)] AS p50_latency_ms,
  APPROX_QUANTILES(latency_ms, 100)[OFFSET(95)] AS p95_latency_ms,
  APPROX_QUANTILES(latency_ms, 100)[OFFSET(99)] AS p99_latency_ms,
  MAX(latency_ms) AS max_latency_ms
FROM `analytics.conversation_events`
WHERE role = 'assistant'
  AND latency_ms IS NOT NULL
GROUP BY agent, date
ORDER BY date DESC, agent;

-- DLP redaction statistics
CREATE OR REPLACE VIEW `analytics.dlp_statistics` AS
SELECT
  DATE(ts) AS date,
  UNNEST(redaction_flags) AS info_type,
  COUNT(*) AS redaction_count
FROM `analytics.conversation_events`
WHERE ARRAY_LENGTH(redaction_flags) > 0
GROUP BY date, info_type
ORDER BY date DESC, redaction_count DESC;

-- Error analysis view
CREATE OR REPLACE VIEW `analytics.error_analysis` AS
SELECT
  DATE(ts) AS date,
  agent,
  error_code,
  COUNT(*) AS error_count,
  ARRAY_AGG(STRUCT(session_id, ts, text) ORDER BY ts DESC LIMIT 5) AS recent_examples
FROM `analytics.conversation_events`
WHERE error_code IS NOT NULL
GROUP BY date, agent, error_code
ORDER BY date DESC, error_count DESC;

-- Token usage and cost estimation
CREATE OR REPLACE VIEW `analytics.token_usage_daily` AS
SELECT
  DATE(ts) AS date,
  agent,
  model_version,
  COUNT(*) AS request_count,
  SUM(tokens_prompt) AS total_prompt_tokens,
  SUM(tokens_output) AS total_output_tokens,
  SUM(tokens_prompt + tokens_output) AS total_tokens,
  -- Placeholder cost calculation (adjust pricing as needed)
  -- Gemini 2.5 Pro: $0.00125 per 1K input tokens, $0.005 per 1K output tokens
  -- Gemini 2.5 Flash: $0.000075 per 1K input tokens, $0.0003 per 1K output tokens
  CASE 
    WHEN model_version LIKE '%pro%' THEN
      (SUM(tokens_prompt) / 1000.0 * 0.00125) + (SUM(tokens_output) / 1000.0 * 0.005)
    WHEN model_version LIKE '%flash%' THEN
      (SUM(tokens_prompt) / 1000.0 * 0.000075) + (SUM(tokens_output) / 1000.0 * 0.0003)
    ELSE 0
  END AS estimated_cost_usd
FROM `analytics.conversation_events`
WHERE role = 'assistant'
  AND tokens_prompt IS NOT NULL
GROUP BY date, agent, model_version
ORDER BY date DESC, estimated_cost_usd DESC;


