# 運用Runbook - カード会社向けAIエージェント PoC

**バージョン**: 1.0  
**最終更新**: 2025-10-03  
**対象環境**: dev / stg / prd

---

## 目次

1. [緊急連絡先](#緊急連絡先)
2. [障害対応フロー](#障害対応フロー)
3. [緊急停止手順](#緊急停止手順)
4. [モデル/プロンプトのロールバック](#モデルプロンプトのロールバック)
5. [手動ハンドオフ](#手動ハンドオフ)
6. [よくある問題と対処法](#よくある問題と対処法)
7. [監視項目とアラート](#監視項目とアラート)
8. [定期メンテナンス](#定期メンテナンス)

---

## 緊急連絡先

### エスカレーション順序

1. **オンコールエンジニア**（24/7）
   - Slack: `#ai-agent-oncall`
   - PagerDuty: ai-agent-team

2. **プロダクトオーナー**（平日9-18時）
   - Email: po-ai-agent@example.com
   - 内線: xxxx

3. **セキュリティチーム**（重大インシデント時）
   - Email: security@example.com
   - ホットライン: 0120-xxx-xxx

### Google Chat通知

障害時の自動通知先：
- Space: `AI Agent Operations`
- Webhook URL: （Secret Managerに保管）

---

## 障害対応フロー

### 1. 障害検知

**トリガー**:
- Cloud Monitoring アラート
- ユーザーからの問い合わせ
- 手動監視での発見

### 2. 初動対応（5分以内）

1. **Slack/Chatで宣言**
   ```
   🚨 [INCIDENT] AI Agent システム障害検知
   - 影響: Gateway応答遅延
   - 開始時刻: 2025-10-03 14:30
   - 担当: @oncall-engineer
   ```

2. **影響範囲の確認**
   - Cloud Monitoring ダッシュボードを確認
   - エラー率、レイテンシ、トラフィック量
   - 影響を受けているサービス（Gateway/Router/Agent）

3. **重大度判定**
   - **P0（Critical）**: 全サービス停止、データ漏洩
   - **P1（High）**: 一部機能停止、p95 > 5s
   - **P2（Medium）**: 性能劣化、p95 > 2.5s
   - **P3（Low）**: 軽微な問題、監視ログのみ

### 3. 対応実施

重大度に応じて以下を実施：

#### P0/P1: 緊急停止を検討

→ [緊急停止手順](#緊急停止手順) 参照

#### P2: 一時的な軽減策

- トラフィック制限（Cloud Armor rate limit引き上げ）
- モデル切り替え（Pro → Flash）
- DLP一時バイパス（セキュリティ承認必須）

### 4. 復旧

1. 根本原因の特定
2. 修正の実施
3. 段階的な復旧（rollout_pct を段階的に上げる）
4. 監視強化（1時間）

### 5. 事後対応

- インシデントレポート作成（24時間以内）
- ポストモーテム（1週間以内）
- 再発防止策の実施

---

## 緊急停止手順

### 全サービス停止（P0相当）

**実施判断者**: プロダクトオーナー or セキュリティチーム責任者

**手順**:

1. **Cloud Runサービスの停止**

```bash
# dev環境の場合
export ENV=dev
export PROJECT_ID=ccai-dev

# 全サービスを停止
gcloud run services update gateway --region asia-northeast1 --project ${PROJECT_ID} --no-traffic
gcloud run services update router --region asia-northeast1 --project ${PROJECT_ID} --no-traffic
gcloud run services update agent-lt --region asia-northeast1 --project ${PROJECT_ID} --no-traffic
gcloud run services update agent-cl --region asia-northeast1 --project ${PROJECT_ID} --no-traffic
```

2. **Cloud Armorで全トラフィック遮断**

```bash
# 緊急用ルール作成
gcloud compute security-policies rules create 1 \
  --security-policy ai-agent-armor-policy \
  --action "deny(403)" \
  --src-ip-ranges "0.0.0.0/0" \
  --description "Emergency block - all traffic"
```

3. **メンテナンスページの表示**

```bash
# 静的メンテナンスページを配信
gcloud run services update web --region asia-northeast1 \
  --image gcr.io/${PROJECT_ID}/maintenance:latest
```

4. **関係者への通知**

- Google Chat（自動）
- メール（手動）
- ステータスページ更新

### 部分停止（特定サービスのみ）

**Router停止**（意図分類が不安定な場合）:

```bash
# Routerを停止し、全てFAQへフォールバック
gcloud run services update router --no-traffic --region asia-northeast1
```

**特定エージェント停止**:

```bash
# 紛失盗難エージェントのみ停止
gcloud run services update agent-lt --no-traffic --region asia-northeast1

# routing.yamlを更新してフォールバック先を変更
# → Cloud Storageのポリシーファイルを編集し、Routerが自動リロード
```

---

## モデル/プロンプトのロールバック

### モデルバージョンのロールバック

**症状**: モデル応答の品質劣化、エラー率上昇

**手順**:

1. **現在のバージョン確認**

```bash
# Routerの現在のモデル確認
gcloud run services describe router --region asia-northeast1 --format="value(spec.template.spec.containers[0].env[?name=='MODEL_NAME'].value)"
```

2. **前バージョンへロールバック**

```bash
# 環境変数を更新（例: gemini-2.5-pro → gemini-1.5-pro）
gcloud run services update router --region asia-northeast1 \
  --update-env-vars MODEL_NAME=gemini-1.5-pro,PROMPT_VERSION=v0.9
```

3. **段階的展開**

```bash
# 10%のトラフィックで検証
gcloud run services update-traffic router --region asia-northeast1 \
  --to-revisions LATEST=10,PREVIOUS=90

# 問題なければ徐々に増加
gcloud run services update-traffic router --region asia-northeast1 \
  --to-revisions LATEST=50,PREVIOUS=50

# 最終的に100%
gcloud run services update-traffic router --region asia-northeast1 \
  --to-latest
```

### プロンプトのロールバック

**手順**:

1. **Gitで前バージョンを確認**

```bash
cd shared/prompts/
git log router.prompt.md

# 前バージョンをチェックアウト
git checkout <commit-hash> router.prompt.md
```

2. **プロンプトバージョンを更新**

```bash
# 環境変数で明示的にバージョン指定
gcloud run services update router --region asia-northeast1 \
  --update-env-vars PROMPT_VERSION=v0.9
```

3. **検証**

```bash
# テストプロンプトで動作確認
cd services/router
pnpm test:eval
```

---

## 手動ハンドオフ

### Google Chat連携での起票

**トリガー**: ルーターが `handoff` を返した場合

**自動処理**:

1. Firestoreの `tickets` コレクションに起票

```javascript
{
  ticket_id: "TKT-2025-123456",
  session_id: "sess_xxx",
  created_at: Timestamp,
  reason: "low_confidence" | "system_error" | "user_request",
  context: {
    intent: "unknown",
    last_messages: [...],
    user_id: "user_xxx"
  },
  status: "open",
  assigned_to: null
}
```

2. Google Chatへ通知

```
🎫 新規チケット: TKT-2025-123456

理由: 意図分類の信頼度が低い (0.45)
セッションID: sess_xxx
ユーザーID: user_xxx

最後の発話:
「カードについて教えて」

対応: 
- Firestoreで詳細確認
- ユーザーに電話/メールで連絡
```

### 手動対応手順

1. **Firestoreでチケット確認**

```bash
# Firestoreコンソールで tickets/{ticket_id} を開く
# または CLIで
gcloud firestore documents describe \
  --collection=tickets \
  --document=TKT-2025-123456
```

2. **セッション履歴を参照**

```sql
-- BigQueryで過去の会話を確認
SELECT ts, role, text
FROM `analytics.conversation_events`
WHERE session_id = 'sess_xxx'
ORDER BY ts DESC
LIMIT 50;
```

3. **ユーザーに連絡**

- 電話: 登録電話番号
- メール: 登録メールアドレス
- 対応内容をチケットに記録

4. **チケットクローズ**

```javascript
// Firestoreでステータス更新
{
  status: "resolved",
  resolved_at: Timestamp,
  resolved_by: "operator_name",
  resolution: "ユーザーに電話で回答済み"
}
```

---

## よくある問題と対処法

### 1. p95レイテンシが2.5sを超える

**原因候補**:
- Vertex API の遅延
- DLP処理の遅延
- Firestore読み書きの遅延

**対処法**:

1. **Vertex APIレイテンシを確認**

```bash
# Cloud Monitoringでメトリクス確認
gcloud monitoring time-series list \
  --filter='metric.type="run.googleapis.com/request_latencies"'
```

2. **DLPをバイパス（一時的）**

```bash
# 環境変数で無効化（セキュリティ承認必須）
gcloud run services update gateway --region asia-northeast1 \
  --update-env-vars DLP_ENABLED=false
```

3. **モデルをFlashに切り替え**

```bash
# Routerを高速モデルに変更
gcloud run services update router --region asia-northeast1 \
  --update-env-vars MODEL_NAME=gemini-2.5-flash
```

### 2. DLPで未マスクPIIが検出された

**重大度**: P0（データ漏洩リスク）

**即座に実施**:

1. 該当ログを特定・削除

```sql
-- BigQueryで該当レコードを削除
DELETE FROM `analytics.conversation_events`
WHERE session_id = 'sess_xxx' AND ts > '2025-10-03 14:00:00';
```

2. DLPテンプレートを見直し

```bash
cd infra/terraform/modules/dlp
# テンプレート設定を確認・修正
terraform plan
terraform apply
```

3. セキュリティチームに報告

### 3. ルーティング精度が92%を下回る

**対処法**:

1. オフライン評価を実施

```bash
cd services/router
pnpm run eval
```

2. 誤分類パターンを分析

```sql
SELECT predicted_intent, true_intent, COUNT(*) as count
FROM `analytics.router_accuracy`
WHERE classification_result = 'incorrect'
GROUP BY predicted_intent, true_intent
ORDER BY count DESC;
```

3. プロンプトまたはルールベースフィルタを調整

---

## 監視項目とアラート

### Cloud Monitoring ダッシュボード

**URL**: `https://console.cloud.google.com/monitoring/dashboards/custom/ai-agent-dashboard`

**主要メトリクス**:

| メトリクス | SLO | アラート閾値 |
|-----------|-----|------------|
| p95レイテンシ | < 2.5s | > 2.5s（5分継続） |
| エラー率 | < 2% | > 2%（5分継続） |
| DLQ メッセージ数 | 0 | > 0（5分継続） |
| ルーティング精度 | ≥ 92% | < 92%（1日平均） |
| FCR | ≥ 60% | < 60%（1週平均） |

### アラート通知先

- **Critical (P0/P1)**: PagerDuty → オンコール
- **Medium (P2)**: Google Chat → `#ai-agent-ops`
- **Low (P3)**: Emailのみ

---

## 定期メンテナンス

### 日次

- [ ] ダッシュボードの目視確認（朝会）
- [ ] DLQの確認と再送
- [ ] 前日のインシデント件数確認

### 週次

- [ ] ルーティング精度の評価（サンプリング200ターン）
- [ ] コスト分析（トークン使用量）
- [ ] ログ保持期間の確認（180日以上は削除）

### 月次

- [ ] セキュリティスキャン（DLP設定の再確認）
- [ ] モデルバージョンの見直し
- [ ] Terraformドリフト検出
- [ ] 障害対応レビュー（ポストモーテム振り返り）

### 四半期

- [ ] ディザスタリカバリ訓練
- [ ] 権限レビュー（IAM最小権限の再確認）
- [ ] コスト最適化レビュー

---

## 付録: コマンドリファレンス

### ログ確認

```bash
# Gatewayのログ（直近1時間）
gcloud logging read "resource.type=cloud_run_revision AND resource.labels.service_name=gateway" \
  --limit 50 --format json --freshness 1h

# エラーログのみ
gcloud logging read "resource.type=cloud_run_revision AND severity>=ERROR" \
  --limit 50 --format json --freshness 1h
```

### サービス状態確認

```bash
# 全サービスのステータス
gcloud run services list --region asia-northeast1

# 特定サービスの詳細
gcloud run services describe gateway --region asia-northeast1
```

### Firestore操作

```bash
# セッション確認
gcloud firestore documents list --collection=sessions --limit 10

# 特定セッション削除（GDPR対応など）
gcloud firestore documents delete sessions/sess_xxx
```

---

**担当**: AI Agent運用チーム  
**レビュー周期**: 四半期ごと  
**次回レビュー**: 2026-01-03


