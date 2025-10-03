# Terraform Infrastructure

このディレクトリはAIエージェントシステムのGCPインフラストラクチャを定義しています。

## 構成

```
infra/terraform/
├── main.tf              # メインの構成
├── providers.tf         # プロバイダー設定
├── variables.tf         # 変数定義
├── outputs.tf           # 出力値
├── terraform.tfvars     # 環境別の変数値（gitignore）
└── modules/             # 再利用可能なモジュール
    ├── service_accounts/
    ├── pubsub/
    ├── bigquery/
    ├── dlp/
    ├── identity_platform/
    ├── recaptcha/
    ├── armor/
    ├── run/
    ├── dataflow/
    ├── monitoring/
    └── billing/
```

## 前提条件

1. Terraform 1.5以上
2. gcloud CLI（認証済み）
3. GCPプロジェクトの作成
4. オーナー権限またはそれに準ずる権限

## セットアップ

### 1. プロジェクト作成

```bash
# 新しいGCPプロジェクト作成
gcloud projects create ccai-dev --name="AI Agent Dev"

# プロジェクトIDを環境変数に設定
export PROJECT_ID="ccai-dev"
export REGION="asia-northeast1"

# Billing アカウントを関連付け
gcloud beta billing projects link ${PROJECT_ID} \
  --billing-account=XXXXXX-XXXXXX-XXXXXX
```

### 2. Terraform初期化

```bash
cd infra/terraform

# 初期化
terraform init

# 変数ファイル作成
cat > terraform.tfvars <<EOF
project_id = "${PROJECT_ID}"
region     = "${REGION}"
environment = "dev"
prefix     = "ccai"

# オプション: 通知用メール
notification_email = "your-email@example.com"

# オプション: 予算アラート
budget_amount = 1000  # USD
EOF
```

### 3. プラン確認

```bash
terraform plan
```

### 4. 適用

```bash
# 初回は段階的に適用を推奨
# まずAPI有効化のみ
terraform apply -target=google_project_service.required_apis

# 確認後、全体を適用
terraform apply
```

## 環境別のデプロイ

### dev環境

```bash
terraform workspace new dev
terraform workspace select dev
terraform apply -var-file=environments/dev.tfvars
```

### stg環境

```bash
terraform workspace new stg
terraform workspace select stg
terraform apply -var-file=environments/stg.tfvars
```

### prd環境

```bash
terraform workspace new prd
terraform workspace select prd
terraform apply -var-file=environments/prd.tfvars
```

## モジュール説明

### service_accounts

各Cloud RunサービスおよびDataflow用のサービスアカウントを作成します。

### pubsub

- `events.conversation`: 対話イベント
- `events.agent_action`: エージェントアクション
- `events.dlq`: Dead Letter Queue

### bigquery

`analytics` データセットとテーブル（`conversation_events`, `agent_actions`）を作成します。

### dlp

Cloud DLPのInspectテンプレートとDeIdentifyテンプレートを作成します。

### identity_platform

Firebase Authentication / Identity Platformを設定します。

### recaptcha

reCAPTCHA Enterpriseのキーを作成します。

### armor

Cloud Armor WAFポリシーを作成します。

### run

各Cloud Runサービス（Gateway, Router, Agent-LT, Agent-CL）のIAC定義（※別途デプロイが必要）。

### dataflow

Pub/SubからBigQueryへのストリーミングパイプラインを設定します。

### monitoring

Cloud Monitoringダッシュボードとアラートポリシーを作成します。

### billing

予算アラートを設定します。

## 運用

### 状態の確認

```bash
terraform show
terraform output
```

### リソースの削除

```bash
# 注意: 本番環境では慎重に実施
terraform destroy
```

### 状態のバックアップ

```bash
# GCS バックエンドを使用（推奨）
# providers.tfのbackendセクションのコメントを解除し、
# 事前にバケットを作成してください

gsutil mb gs://ccai-terraform-state
gsutil versioning set on gs://ccai-terraform-state
```

## トラブルシューティング

### API有効化エラー

```bash
# 手動でAPI有効化
gcloud services enable run.googleapis.com \
  aiplatform.googleapis.com \
  bigquery.googleapis.com \
  --project=${PROJECT_ID}
```

### 権限エラー

```bash
# 必要な権限をサービスアカウントに付与
gcloud projects add-iam-policy-binding ${PROJECT_ID} \
  --member="user:your-email@example.com" \
  --role="roles/editor"
```

### 状態ロック

```bash
# 強制的にロック解除（慎重に）
terraform force-unlock <LOCK_ID>
```

## セキュリティ

- `terraform.tfvars` は `.gitignore` に含めてください
- 秘密情報はSecret Managerに保管してください
- 本番環境では状態ファイルをGCSにバックアップしてください
- IAM権限は最小権限の原則に従ってください

## 参考資料

- [Terraform GCP Provider](https://registry.terraform.io/providers/hashicorp/google/latest/docs)
- [Cloud Run Terraform](https://cloud.google.com/run/docs/deploying-source-code)
- [Vertex AI Terraform](https://cloud.google.com/vertex-ai/docs/start/use-terraform)


