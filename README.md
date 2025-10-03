# カード会社向け 汎用AIエージェント PoC

GCP（Cloud Run + Vertex AI）を使用したカード会社向けAIエージェントシステムのPoC実装です。

## 概要

このシステムは以下のコンポーネントで構成されています：

- **フロントエンド**: React/Vite SPA（SSEストリーミング対応）
- **Gateway**: 認証/DLP/reCAPTCHAの入口（Cloud Run）
- **Router**: 意図分類とエージェント振り分け（Cloud Run + Vertex AI）
- **専門エージェント**: 紛失盗難対応、枠増額申請（各Cloud Run + Vertex AI）
- **データ基盤**: Firestore（セッション）、BigQuery（ログ/分析）、Pub/Sub（イベント）

## アーキテクチャ

```
User → [SPA] → [Gateway] → [Router] → [Agent-LT / Agent-CL]
                    ↓           ↓            ↓
                 [DLP]    [Vertex AI]   [API Gateway]
                    ↓           ↓            ↓
              [Pub/Sub] → [Dataflow] → [BigQuery]
                                            ↓
                                    [Looker Studio]
```

## リポジトリ構造

```
.
├── apps/
│   └── web/                    # フロントエンドSPA (React/Vite)
├── services/
│   ├── gateway/                # APIゲートウェイ（認証/DLP/SSE）
│   ├── router/                 # エージェントルーター
│   ├── agent-lt/               # 紛失盗難エージェント
│   └── agent-cl/               # 枠増額エージェント
├── shared/
│   ├── lib/                    # 共通ライブラリ
│   ├── prompts/                # プロンプトテンプレート（バージョン管理）
│   └── config/                 # ルーティング設定等
├── infra/
│   └── terraform/              # GCP インフラストラクチャ定義
│       ├── modules/            # Terraformモジュール
│       │   ├── pubsub/
│       │   ├── dlp/
│       │   ├── dataflow/
│       │   ├── identity_platform/
│       │   ├── armor/
│       │   ├── run/
│       │   └── billing/
│       ├── main.tf
│       ├── providers.tf
│       └── variables.tf
├── analytics/
│   └── bq/                     # BigQueryスキーマ/DDL
│       ├── ddl.sql
│       └── eval_view.sql
├── docs/                       # ドキュメント
│   ├── analytics.md
│   ├── auth.md
│   ├── ops-chat.md
│   ├── runbook.md
│   └── perf-test.md
├── tests/
│   └── load/                   # 負荷テストスクリプト
├── SPEC.md                     # システム仕様書
├── TODO.md                     # 実装タスク一覧
└── README.md                   # このファイル
```

## 前提条件

### 開発環境

- Node.js 20.x以上
- pnpm 8.x以上
- Terraform 1.5以上
- gcloud CLI（認証済み）

### GCP環境

- GCPプロジェクト（dev/stg/prd）
- 必要なAPI有効化：
  - Cloud Run API
  - Vertex AI API
  - BigQuery API
  - Pub/Sub API
  - Cloud DLP API
  - reCAPTCHA Enterprise API
  - Identity Platform
  - Secret Manager API

## セットアップ

### 1. 依存関係のインストール

```bash
# ルートディレクトリで実行
pnpm install
```

### 2. GCPインフラのデプロイ

```bash
cd infra/terraform

# 環境変数設定
export GCP_PROJECT_ID="your-project-id"
export GCP_REGION="asia-northeast1"

# 初期化
terraform init

# プラン確認
terraform plan -var="project_id=${GCP_PROJECT_ID}" -var="region=${GCP_REGION}"

# 適用
terraform apply -var="project_id=${GCP_PROJECT_ID}" -var="region=${GCP_REGION}"
```

### 3. BigQueryスキーマの作成

```bash
cd analytics/bq
bq query --use_legacy_sql=false < ddl.sql
```

### 4. 各サービスのビルドとデプロイ

```bash
# Gateway
cd services/gateway
pnpm install
pnpm build
gcloud run deploy gateway --source . --region asia-northeast1

# Router
cd ../router
pnpm install
pnpm build
gcloud run deploy router --source . --region asia-northeast1

# Agent-LT (紛失盗難)
cd ../agent-lt
pnpm install
pnpm build
gcloud run deploy agent-lt --source . --region asia-northeast1

# Agent-CL (枠増額)
cd ../agent-cl
pnpm install
pnpm build
gcloud run deploy agent-cl --source . --region asia-northeast1
```

### 5. フロントエンドのビルドとデプロイ

```bash
cd apps/web
pnpm install
pnpm build

# Cloud Runへデプロイ、または静的ホスティング
gcloud run deploy web --source . --region asia-northeast1
```

## 開発

### ローカル開発サーバー

```bash
# フロントエンド
cd apps/web
pnpm dev

# 各サービス
cd services/gateway  # または router, agent-lt, agent-cl
pnpm dev
```

### テスト

```bash
# 全体のテスト
pnpm test

# 特定サービスのテスト
cd services/gateway
pnpm test

# DLPテスト
cd services/gateway
pnpm test:dlp
```

### Linting

```bash
# 全体
pnpm lint

# 特定サービス
cd services/gateway
pnpm lint
```

## 環境変数

各サービスで必要な環境変数：

### Gateway

```
PROJECT_ID=your-gcp-project
REGION=asia-northeast1
DLP_INSPECT_TEMPLATE=projects/.../inspectTemplates/...
DLP_DEID_TEMPLATE=projects/.../deidentifyTemplates/...
RECAPTCHA_PROJECT_ID=your-project
RECAPTCHA_SITE_KEY=your-site-key
ROUTER_SERVICE_URL=https://router-...run.app
FIRESTORE_DATABASE=(default)
```

### Router

```
PROJECT_ID=your-gcp-project
REGION=asia-northeast1
MODEL_NAME=gemini-2.5-flash
PROMPT_VERSION=v1.0
ROUTING_POLICY_BUCKET=your-config-bucket
AGENT_LT_URL=https://agent-lt-...run.app
AGENT_CL_URL=https://agent-cl-...run.app
```

### Agent-LT / Agent-CL

```
PROJECT_ID=your-gcp-project
REGION=asia-northeast1
MODEL_NAME=gemini-2.5-pro
PROMPT_VERSION=v1.0
API_GATEWAY_URL=https://your-api-gateway.com
```

## モニタリング

### Cloud Monitoring

- ダッシュボード: [GCPコンソール > Monitoring]
- SLI/SLO:
  - p95レイテンシ < 2.5s
  - ルーティング精度 ≥ 92%
  - FCR ≥ 60%

### ログ

- アプリケーションログ: Cloud Logging
- 対話ログ: BigQuery `analytics.conversation_events`
- アクションログ: BigQuery `analytics.agent_actions`

### アラート

- p95 > 2.5s が5分継続
- DLQ > 0 が5分継続
- エラー率 > 2%

## デプロイ戦略

### 段階的ロールアウト

`shared/config/routing.yaml` で制御：

```yaml
version: 1
rollout_pct: 10  # 全体の10%に新バージョン適用
routes:
  - intent: "lost_theft"
    agent: "agent_lost_theft"
    rollout_pct: 5  # この意図のみ5%
```

### モデル/プロンプトのバージョン管理

環境変数 `MODEL_NAME`, `PROMPT_VERSION` で制御。
BigQueryログに記録されるため、A/Bテスト結果の分析が可能。

## トラブルシューティング

詳細は `docs/runbook.md` を参照。

### よくある問題

1. **DLP エラー**
   - InfoType設定を確認
   - テンプレートIDが正しいか確認

2. **認証エラー**
   - Identity Platform設定を確認
   - サービスアカウント権限を確認

3. **ルーティング精度低下**
   - プロンプトバージョンを確認
   - オフライン評価を実行

## セキュリティ

- PAN（カード番号）の入力は**全面禁止**
- すべてのPIIはCloud DLPでマスキング（入力・出力・保存前の三段階）
- Cloud Armor（WAF）によるレート制限
- reCAPTCHA Enterprise（スコア0.7）によるボット対策
- 最小権限IAMポリシー

## コントリビューション

1. featureブランチを作成
2. 変更を実装
3. テストを追加/更新
4. PRを作成
5. レビュー後マージ

## ライセンス

社内専用

## 参照ドキュメント

- [SPEC.md](./SPEC.md) - システム仕様書
- [TODO.md](./TODO.md) - 実装タスク一覧
- [docs/runbook.md](./docs/runbook.md) - 運用手順書
- [docs/analytics.md](./docs/analytics.md) - 分析基盤ドキュメント

---

**バージョン**: 1.0（PoC版）  
**最終更新**: 2025-10-03


