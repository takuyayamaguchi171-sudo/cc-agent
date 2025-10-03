# 分析基盤ドキュメント

**バージョン**: 1.0  
**最終更新**: 2025-10-03

---

## 概要

AIエージェントシステムの全ての対話ログとメタデータをBigQueryに集約し、Looker Studioで可視化します。

---

## データフロー

```
[Services] → [Pub/Sub] → [Dataflow] → [BigQuery] → [Looker Studio]
                ↓
            [DLQ]（エラー時）
```

### 1. Pub/Sub トピック

| トピック名 | 説明 | メッセージ形式 |
|-----------|------|--------------|
| `events.conversation` | 対話イベント | `conversation_events` スキーマ |
| `events.agent_action` | エージェントアクション | `agent_actions` スキーマ |
| `events.feedback` | ユーザーフィードバック | `feedback` スキーマ |

### 2. Dataflow ジョブ

**テンプレート**: Pub/Sub to BigQuery（Flex Template）

**設定**:
- 入力: `events.conversation`, `events.agent_action`
- 出力: `analytics.conversation_events`, `analytics.agent_actions`
- Dead Letter Queue: `events.dlq`
- ワーカー数: 自動スケール（1〜10）

**起動コマンド**:

```bash
gcloud dataflow flex-template run pubsub-to-bq-conversation \
  --template-file-gcs-location gs://dataflow-templates/latest/flex/PubSub_to_BigQuery_Flex \
  --region asia-northeast1 \
  --parameters \
inputSubscription=projects/${PROJECT_ID}/subscriptions/events-conversation-sub,\
outputTableSpec=${PROJECT_ID}:analytics.conversation_events,\
outputDeadletterTable=${PROJECT_ID}:analytics.dlq
```

---

## BigQuery スキーマ

詳細は [`analytics/bq/ddl.sql`](../analytics/bq/ddl.sql) 参照。

### 主要テーブル

#### 1. `conversation_events`

対話の全イベント（ユーザー発話、AI応答、システムメッセージ）

**パーティション**: DATE(ts)  
**クラスタリング**: session_id, agent

**主要フィールド**:
- `ts`: イベント発生時刻
- `session_id`: セッションID
- `role`: user | assistant | system
- `text`: 発話内容（DLP済み）
- `intent`: 分類された意図
- `agent`: 処理したエージェント
- `latency_ms`: 応答時間
- `model_version`: 使用モデル
- `redaction_flags`: マスクされたInfoType

**サンプルクエリ**:

```sql
-- 直近24時間のエラー率
SELECT
  DATE(ts) as date,
  agent,
  COUNTIF(error_code IS NOT NULL) / COUNT(*) as error_rate
FROM `analytics.conversation_events`
WHERE ts >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY date, agent;
```

#### 2. `agent_actions`

エージェントのツール呼び出しと外部API連携ログ

**パーティション**: DATE(ts)  
**クラスタリング**: session_id, agent

**主要フィールド**:
- `action_name`: freeze_card, submit_limit_request など
- `request`: リクエストペイロード（DLP済み）
- `response`: レスポンスペイロード（DLP済み）
- `status`: success | error | pending

**サンプルクエリ**:

```sql
-- アクション別の成功率
SELECT
  agent,
  action_name,
  COUNTIF(status = 'success') / COUNT(*) as success_rate,
  COUNT(*) as total_count
FROM `analytics.agent_actions`
WHERE DATE(ts) = CURRENT_DATE()
GROUP BY agent, action_name
ORDER BY total_count DESC;
```

#### 3. `conversation_summary`

セッション単位の要約（VOC分析用）

**主要フィールド**:
- `resolved`: 問題が解決したか
- `handoff_to_human`: 人手に転送したか
- `satisfaction_score`: 満足度スコア（0〜1）

---

## ビュー

事前定義されたビューは [`analytics/bq/eval_view.sql`](../analytics/bq/eval_view.sql) 参照。

### 主要ビュー

| ビュー名 | 説明 | 用途 |
|---------|------|------|
| `router_accuracy` | ルーティング精度 | オフライン評価 |
| `router_metrics_daily` | 日次精度メトリクス | SLOモニタリング |
| `agent_performance` | エージェント別パフォーマンス | KPIダッシュボード |
| `latency_metrics` | レイテンシ分析 | SLOモニタリング |
| `dlp_statistics` | DLP統計 | セキュリティ監査 |
| `token_usage_daily` | トークン使用量と推定コスト | コスト管理 |

---

## Looker Studio ダッシュボード

### セットアップ手順

1. **BigQueryデータソース接続**

   - Looker Studioを開く: https://lookerstudio.google.com/
   - 「データソースを追加」→「BigQuery」
   - プロジェクト: `ccai-dev` / データセット: `analytics`
   - テーブル: `conversation_events`, `agent_actions`, `conversation_summary`

2. **ダッシュボード作成**

   - 「レポートを作成」
   - 以下のチャートを追加

### 推奨チャート

#### 1. 概要ページ

**KPIスコアカード**:
- 総セッション数（今日/今週/今月）
- FCR（First Contact Resolution率）
- 平均満足度スコア
- エラー率

**時系列グラフ**:
- 日次セッション数（折れ線）
- 意図別セッション数（積み上げ棒）

**円グラフ**:
- 意図別割合（lost_theft / credit_limit / その他）
- エージェント別処理割合

#### 2. パフォーマンスページ

**テーブル**:
- エージェント別メトリクス
  - セッション数
  - 解決率
  - 転送率
  - 平均ターン数
  - 平均満足度

**ヒートマップ**:
- 時間帯別セッション数

**レイテンシ分布**:
- p50 / p95 / p99（折れ線）

#### 3. ルーティング精度ページ

**混同行列（Table）**:
- 行: 真の意図
- 列: 予測された意図
- 値: 件数

**精度トレンド（折れ線）**:
- 日次精度（router_metrics_daily ビュー使用）

**信頼度分布（ヒストグラム）**:
- 信頼度スコアの分布

#### 4. コスト分析ページ

**トークン使用量（積み上げ棒）**:
- 日次トークン数（入力/出力別）

**推定コスト（折れ線）**:
- 日次推定コスト（USD）
- モデル別コスト比較

#### 5. セキュリティ監査ページ

**DLP統計（テーブル）**:
- InfoType別マスク件数
- 日次推移

**異常検知（スコアカード）**:
- 未マスクPII件数（アラート: >0）
- DLQメッセージ数（アラート: >0）

---

## データ保持ポリシー

| データ | 保持期間 | 削除方法 |
|-------|---------|---------|
| `conversation_events` | 180日 | パーティション期限切れで自動削除 |
| `agent_actions` | 180日 | パーティション期限切れで自動削除 |
| `conversation_summary` | 365日 | 手動削除（必要に応じ） |

**設定例**:

```sql
-- パーティション期限設定（DDL内）
ALTER TABLE `analytics.conversation_events`
SET OPTIONS (
  partition_expiration_days = 180
);
```

---

## VOC（Voice of Customer）分析

### 基本分析

**満足度トレンド**:

```sql
SELECT
  DATE(created_at) as date,
  AVG(satisfaction_score) as avg_satisfaction,
  COUNT(*) as session_count
FROM `analytics.conversation_summary`
WHERE satisfaction_score IS NOT NULL
GROUP BY date
ORDER BY date DESC;
```

**解決率の推移**:

```sql
SELECT
  DATE(created_at) as date,
  intent,
  COUNTIF(resolved) / COUNT(*) as resolution_rate
FROM `analytics.conversation_summary`
GROUP BY date, intent
ORDER BY date DESC;
```

### 将来の拡張（v1.1〜）

- **埋め込みベースのクラスタリング**
  - text-embedding-004でベクトル化
  - K-meansでトピック抽出
  - 自動要約生成

- **感情分析**
  - Vertex AI Natural Language API
  - ネガティブフィードバックの自動検出

---

## アラート設定

### Cloud Monitoring アラート

**1. DLQ滞留アラート**:

```yaml
displayName: "DLQ Messages Detected"
conditions:
  - displayName: "DLQ count > 0"
    conditionThreshold:
      filter: 'metric.type="pubsub.googleapis.com/subscription/num_undelivered_messages" AND resource.labels.subscription_id="events-dlq-sub"'
      comparison: COMPARISON_GT
      thresholdValue: 0
      duration: 300s
notificationChannels:
  - projects/ccai-dev/notificationChannels/google-chat
```

**2. ログ到達率低下アラート**:

```sql
-- Scheduled Query（毎時実行）
WITH expected AS (
  SELECT COUNT(*) as count FROM `analytics.conversation_events`
  WHERE ts >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 HOUR)
),
actual AS (
  SELECT COUNT(*) as count FROM `logs.application_logs`
  WHERE ts >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 HOUR)
)
SELECT
  actual.count / expected.count as arrival_rate
FROM expected, actual
HAVING arrival_rate < 0.99;  -- 99%未満でアラート
```

---

## トラブルシューティング

### 問題1: ログがBigQueryに到達しない

**確認手順**:

1. Pub/Subトピックにメッセージが届いているか

```bash
gcloud pubsub subscriptions pull events-conversation-sub --limit=5
```

2. Dataflowジョブのステータス確認

```bash
gcloud dataflow jobs list --region asia-northeast1 --status=active
```

3. DLQを確認

```bash
gcloud pubsub subscriptions pull events-dlq-sub --limit=10
```

**対処法**:
- スキーマ不整合 → DDL確認・修正
- Dataflow停止 → 再起動
- 権限不足 → サービスアカウント確認

### 問題2: Looker Studioでデータが表示されない

**確認手順**:

1. BigQueryで直接クエリ実行

```sql
SELECT COUNT(*) FROM `analytics.conversation_events`
WHERE DATE(ts) = CURRENT_DATE();
```

2. データソースの更新日時確認
3. キャッシュクリア

---

## コスト最適化

### 1. クエリコスト削減

- **パーティションフィルタを必須化**

```sql
-- 悪い例（全スキャン）
SELECT * FROM `analytics.conversation_events`;

-- 良い例（パーティションフィルタ）
SELECT * FROM `analytics.conversation_events`
WHERE DATE(ts) = CURRENT_DATE();
```

- **クラスタリングを活用**

```sql
-- session_idでクラスタリングされているため効率的
SELECT * FROM `analytics.conversation_events`
WHERE session_id = 'sess_xxx';
```

### 2. ストレージコスト削減

- 180日以上の古いデータは自動削除
- 不要なカラムは取得しない（SELECT *を避ける）

### 3. Dataflowコスト削減

- オフピーク時はワーカー数を減らす
- Flex Templateでスケーリング設定を最適化

---

**担当**: データ分析チーム  
**レビュー周期**: 四半期ごと  
**次回レビュー**: 2026-01-03


