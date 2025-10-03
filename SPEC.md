# SPEC: カード会社向け 汎用AIエージェント + ルーター + 専門エージェント群（GCP PoC版）

## 0. サマリ

- 金融系カード会社向けの**汎用AIエージェント製品**をGCPで構築する。
- フロントに**汎用AIエージェント（UI+会話制御）**、背後に**専門エージェント群**を並列配置。
- **フロント＝エージェントルーター**がユーザー意図を理解し、適切な専門エージェントへディスパッチ。
- 第1弾の専門エージェントは「**紛失・盗難対応**」「**利用可能枠の増額申請**」。
- すべて**Cloud Run + Vertex AI**を前提。ログは**BigQuery**に蓄積し、**Looker Studio**で可視化。将来的にVOC分析（Vertex AI）を行う。

---

## 1. ゴール / 非ゴール

### ゴール

* GCP上で完結するWebアプリとして、以下を実現
  * 汎用AIエージェントUI（Web）
  * エージェントルーター（意図理解＋振り分け）
  * 専門エージェント2種（紛失盗難／枠増額）
  * 専門エージェントの**動的な追加・削除**（設定駆動）
  * 既存DB/勘定系APIからの**ユーザー情報参照**（読み取り前提）
  * すべての対話・メタ情報の**BigQuery集約**＋Looker Studioで可視化
  * モデル/プロンプト/ポリシーの**バージョン管理**とA/B切替

### 非ゴール

* PAN等の**カード会員機密の直接入力や保存**（PCI DSSの観点で原則扱わない）
* 既存コアシステムの改修（本仕様では**参照系API**の前提）
* 完全自動審査／与信判断（業務規程に基づき**最終判断は人**）

---

## 2. ペルソナ / 主要ユースケース

* **エンドユーザー（カード会員）**
  * 紛失・盗難時の即時連絡と**利用停止**、**再発行**フロー開始
  * 利用可能枠の**一時増額**または**恒久増額の申請**

* **カスタマーサポート/オペレーター**
  * AI対話ログの検索/参照、VOCダッシュボードの確認

* **事業/企画担当**
  * Looker Studioで**問い合わせ動向**、**解決率**、**転送率**を確認

---

## 3. ユーザーフロー（テキスト時系列）

1. ユーザーがWebアプリにアクセス → 同意事項表示（免責/個人情報/録音録画ログ化）
2. セッション確立（匿名 or 会員ログイン）
3. ユーザーが自然文で質問
4. ルーターが**意図分類**＋**スロット抽出**（例：会員認証要否、カード種別、状況）
5. 専門エージェントにディスパッチ
6. 専門エージェントが必要に応じ**社内API**から会員情報を参照（トークン連携）
7. 対話完了 → 要約／評価メタ込みで**BigQuery**へログ集約
8. Looker Studioで可視化、オペレータはモニタリング

---

## 4. システム構成（高レベル）

* **フロントWeb（Cloud Run / Static Hosting可）**
  * SPA（React/Vite想定）+ API呼出
  * SSE（Server-Sent Events）によるストリーミング表示

* **会話バックエンド（Cloud Run）**
  * **汎用AIエージェント**（セッション/ガードレール/返答整形）
  * **エージェントルーター**（意図理解・ポリシー・ルーティング）
  * **専門エージェント群**（紛失盗難 / 枠増額 ほか拡張）

* **AI推論（Vertex AI）**
  * LLM推論（Gemini 2.5 Flash/Pro）／埋め込み（text-embedding-004）／分類

* **データ/連携**
  * 既存会員情報API（読み取り）：**API Gateway**越し
  * セッション/メタ：**Firestore**（TTL: 24h、最大72hまで延長）
  * **Cloud DLP**でPIIマスキング（入力直後・出力直前・保存前の三段適用）

* **ログ/分析**
  * イベントストリーム：**Pub/Sub**
  * 生/整形ログ：**BigQuery**（asia-northeast1、180日保持、DAYパーティション）
  * 可視化：**Looker Studio**

* **運用**
  * IAM / Secret Manager / Cloud Logging & Monitoring / Error Reporting
  * Cloud Armor（WAF）+ reCAPTCHA Enterprise（ボット対策）
  * オプション：VPC-SC、Private Service Connect（将来）

---

## 5. コンポーネント詳細

### 5.1 フロント汎用AI（UI）

* SPAで**会話UI**、認証、同意管理、セッションID付与
* 入出力スキーマ：`/api/chat`（POST）へ送信、ストリーミング表示（SSE）
* アクセシビリティ（WCAG 2.1 AA相当）、多言語（将来）
* API:
  * `POST /api/chat`（SSE）
  * `GET /api/session`
  * `POST /api/feedback`

### 5.2 エージェントルーター（Cloud Run + Vertex AI）

* **機能**
  * 意図分類（例：`lost_theft` / `credit_limit_increase` / その他）
  * 必須スロット抽出（本人確認要否、カード末尾4桁 等）
  * **ルーティングポリシー**（設定駆動；YAML/JSON）
  * フォールバック（不明→人手/FAQ など）

* **ルーティング設定例（YAML）**

```yaml
version: 1
default_agent: "faq"
rollout_pct: 100
routes:
  - intent: "lost_theft"
    agent: "agent_lost_theft"
    auth_required: true
  - intent: "credit_limit_increase"
    agent: "agent_credit_limit"
    auth_required: true
```

* **信頼度しきい値**: 0.60（下回る場合はClarify確認質問 → 不明時はFAQ/人手）
* ポリシーファイルはCloud Storageに保管、起動時ロード＋定期リロード

### 5.3 専門エージェント（Cloud Run + Vertex AI）

* **共通ポリシー（プロンプト契約）**
  * 入力：`session_id`, `user_context`, `slots`, `utterance`, `tools`
  * 出力：`messages[]`, `actions[]`, `next_state`, `handoff`

* **紛失・盗難エージェント**
  * 目的：**利用停止の開始**、**再発行手続きの起票**、要連絡事項の整理
  * ツール：`get_customer_profile`, `get_card_summary`, `create_reissue_ticket`, `freeze_card`
  * 受入基準：
    * 認証済みである（session claim確認）
    * 停止依頼の**受付ID**を発行し、要約に含む（受付IDは社内系で採番、エージェント側は受領提示）
    * 必要な注意事項（警察届出番号 等）を案内

* **枠増額エージェント**
  * 目的：**一時/恒久の増額申請**の前提確認・起票
  * ツール：`get_scoring_factors`, `submit_limit_request`
  * 受入基準：
    * 申請種別・希望額・期間・連絡先を確定
    * **審査は人**へハンドオフ（SLA/目安を提示）
  * 業務ルール（PoC/サンドボックス）：
    * 希望額：現行枠の +10%〜+100%
    * 臨時期間：7〜90日、恒久は審査前提
    * 休日：日本の祝日（PoCはSLA表示のみ）
    * SLA表示：臨時=即時〜当日内（ダミー）、恒久=2〜5営業日（ダミー）

### 5.4 データアクセス・連携

* **既存APIは読み取り中心**（POSTはチケット起票レベル）
* **認証/認可**：
  * 会員ログイン：Identity Platform（Authorization Code + PKCE）
  * 匿名セッション→同一`session_id`のまま昇格可能
  * サービス間：Cloud Run → Cloud Run は IAM 認可＋Google署名IDトークン（aud=受信サービスURL）
  * 鍵配布：Workload Identity（サービスアカウント付与）
  * Secret Manager：外部API鍵のみに限定
* **既存会員API**：API Gateway越し参照（PoCはmTLSなし、将来PSC+mTLS検討）
* **秘密情報**：Secret Manager、サービスアカウントは最小権限

---

## 6. データモデル（概要）

### 6.1 セッション/状態（Firestore想定）

* `sessions`: 
  * フィールド：`session_id`, `user_id?`, `created_at`, `claims`, `consent_flags`, `locale`, `expires_at`
  * TTL：既定24h、ユーザー操作発生時に最大72hまで延長（最後のアクセスで更新）
  * 可視化：Ops用ミニ画面で残存時間表示

* `session_state`: 
  * フィールド：`session_id`, `current_agent`, `slots`, `policy_version`

### 6.2 対話ログ（BigQuery）

* **ロケーション**: `asia-northeast1`
* **保持期間**: 180日（PoC既定、要件次第で延長）

* `analytics.conversation_events`
  * フィールド：`ts`, `session_id`, `user_id?`, `role`(user/assistant/system), `text`, `intent`, `agent`, `latency_ms`, `model_version`, `tokens_prompt`, `tokens_output`, `redaction_flags`, `error_code?`
  * パーティション：DATE(ts)
  * クラスタリング：session_id, agent

* `analytics.agent_actions`
  * フィールド：`ts`, `session_id`, `agent`, `action_name`, `request`, `response`, `status`
  * パーティション：DATE(ts)
  * クラスタリング：session_id, agent

* **追加メタ**
  * `conversation_summary`（自動要約）
  * `satisfaction_signal`（👍/👎, CES推定 など）

### 6.3 ルーティング/設定（Cloud Storage）

* `routing_policies`: versioning, rollout_pct, feature_flags
* 起動時ロード＋定期リロード

> **注**：個人情報は**Cloud DLP**でマスキングしてからBigQueryへ。原文は**短期保存または保存しない**方針を既定。

---

## 7. API設計（外部公開は想定最小限）

* `POST /api/chat`：発話送信 → ストリーミング応答（Server-Sent Events）
* `GET /api/session`：セッション情報取得
* `POST /api/feedback`：対話単位の満足度/評価を送信
* **内部間（ルーター→エージェント）**：HTTP（署名付きIDトークン、VPC内）

---

## 8. セキュリティ / コンプライアンス

### 8.1 DLP/PII保護

* **Cloud DLP テンプレート**：
  * Inspect：`CREDIT_CARD_NUMBER`, `PERSON_NAME`, `EMAIL_ADDRESS`, `PHONE_NUMBER`, `JAPAN_NATIONAL_ID` 等
  * minLikelihood=`LIKELY`、maxFindings=50、サンプリング100%（PoC簡素化）
  
* **DeID（非識別化）**：
  * **PAN（カード番号）は保存・出力とも全面禁止**
  * 検出時：エラー返却＋UIで再入力禁止を案内
  * ログ：`[REDACTED:CCN]`に置換して保存

* **適用タイミング**：入力直後 → 出力直前 → 保存前 の**三段適用**（例外なし）

### 8.2 アクセス制御・監査

* **原則PAN入力禁止**、必要に応じて**トークン化/末尾4桁のみ**
* Cloud Armor（WAF）、reCAPTCHA Enterprise（ボット）
  * action=`chat_submit`、スコアしきい値=0.7
  * 低スコア時は二段階（追加チャレンジ）を要求
* 監査：Cloud Audit Logs、脅威検知：Security Command Center
* ネットワーク：VPC-SC（将来）、Private Service Connect（社内API接続、将来）
* モデル出力の**セーフティガード**（脱線/リーク防止プロンプト＋ポリシー）

---

## 9. モデル / ルーティング

### 9.1 Vertex AI モデル選定

* **ルーター**：Gemini 2.5 Flash
  * temperature=0.2, max_output_tokens=256

* **応答（各エージェント）**：Gemini 2.5 Pro
  * temperature=0.3, max_output_tokens=1024

* **埋め込み**：text-embedding-004

* **トークン制御**：UIで約2Kに抑制、長文は要約投入

### 9.2 ルーティング戦略

* **信頼度しきい値**：0.60
  * ≥0.60：確定ルート
  * <0.60：Clarify（確認質問）→ 不明時はFAQ/人手

* **オフライン評価**：
  * 全トラフィックの10%をサンプリング
  * 週次200ターン目安で人手アノテーション
  * 代表30プロンプトでゴール達成率を監視

---

## 10. フロント / 通信

* **ストリーミング**：SSE（Server-Sent Events）
  * Cloud Run/HTTPで安定、CDN透過
  * WebSocketを使わない理由：スケール時のコネクション維持/ヘルス管理が重く、PoCの価値に直結しにくい

* **reCAPTCHA Enterprise**：
  * action=`chat_submit`、しきい値=0.7
  * 低スコア時は追加チャレンジを要求

---

## 11. ログ / 分析 / 到達保証

### 11.1 ログ経路

* アプリ → **Pub/Sub** → **Dataflow**（BigQuery Storage Write API）→ **BigQuery**
* DLQ（Dead Letter Queue）あり

### 11.2 100%到達保証（PoC基準）

* 「**入力DLP成功 → Pub/Sub publish OK → Storage Write API 成功**」を1トランザクションとして監査
* 未到達率 >0% でアラート

### 11.3 VOC ダッシュボード（初期KPI）

* **FCR（First Contact Resolution）**：人手へ転送なしで意図達成＝1（セッション終端で集計）
* **転送率**：人手/他チャネルへ移行した割合
* **CSAT推定**：👍/👎 または一言評価の感情スコア
* **粒度**：日次（ダッシュボードは日/週切替）
* **共有範囲**：GCPプロジェクト内（PoC）

---

## 12. オブザーバビリティ / SLO

### 12.1 SLI（Service Level Indicators）

* **会話応答p95 < 2.5s**（ストリーミング開始まで）
  * ネットワーク/reCAPTCHA待ち時間は除外
* **ルーティング精度 ≥ 92%**（人手評価/サンプリング）
* **自動解決率（FCR）≥ 60%**（対象ユースケース内）

### 12.2 Error Budget / アラート

* **Error budget**：月間2%
* **アラート閾値**：
  * p95 >2.5s が5分継続
  * DLQ >0 が5分継続

### 12.3 モニタリング

* Cloud Monitoring ダッシュボード
* Error Reporting
* アラート連携（Opsgenie等、将来）

---

## 13. デプロイ / リリース

### 13.1 インフラ

* すべて**Cloud Run**（最小インスタンス=0、CPU割当=リクエスト中）
* IaC：**Terraform**（`run`, `iam`, `bq`, `pubsub`, `dlp`, `armor`, `recaptcha` 等モジュール分割）

### 13.2 環境戦略

* **環境**：dev / stg / prd の3プロジェクト（フォルダ配下・同一組織）
* **命名規約**：`{org}-{env}-{svc}`（例：`ccai-dev-router`）

### 13.3 リリース戦略

* **段階的ロールアウト**：
  * `routing_policies.rollout_pct`（全体割合）で制御
  * intent単位での上書きも可能（例：`lost_theft=10%`）

* **モデル/プロンプト**：
  * `MODEL_NAME`, `PROMPT_V` を環境変数でバージョン管理
  * BigQueryログに記録

---

## 14. スコープ段階

### MVP（PoC）

* 汎用AI UI + ルーター + 2専門エージェント（紛失盗難/枠増額）
* 会員**ログイン任意**（匿名でも案内可、認証必須操作は制限）
* BigQueryログ（最小スキーマ）＋Looker Studioの基本ダッシュボード
* DLPマスキング（入力/出力/保存前の三段適用）
* 運用Runbook（障害/緊急停止/人手エスカレーション）

### v1.1（将来）

* ルーティングAB/オフライン評価パイプライン
* VOC自動クラスタリング（埋め込み＋K-means等）/トピック動向
* エージェント追加を**設定のみで反映**（ホットデプロイ）
* IAP/IdP連携（社内/会員ポータル統合）

---

## 15. 受け入れ基準（抜粋）

### 紛失盗難

* **3ターン以内**に「停止開始」ステータスと**受付ID**を提示
* 注意事項（再発行手数料/到着目安/警察届出番号 等）を要約に含む

### 枠増額

* 申請タイプ（臨時/恒久）・希望額・期間の**スロット充填完了率 ≥ 95%**
* 審査ハンドオフの**チケットID**発行

### 共通

* BigQueryに**100%**の会話ログが到達
* セキュリティスキャン（DLPテスト）で**未マスクPII 0件**

---

## 16. 設計上のトレードオフ

* **セッション状態**：**Firestore**（柔軟/手軽）vs Cloud SQL（厳密トランザクション）
  → MVPは**Firestore**、将来の一貫性要件でCloud SQL/AlloyDB検討

* **ルーティング**：**LLM分類**（柔軟）vs 規則/軽量モデル（安価・安定）
  → 併用（規則→LLMの二段階、失敗時フォールバック）

---

## 17. リスクと軽減策

* **誤停止/誤増額**：**確認プロンプト**+ 二重確認、ログ監査
* **個人情報漏えい**：**DLP前処理**、出力の**ポリシー検閲**
* **依存APIダウン**：**サーキットブレーカー**+ リトライ + 代替ガイダンス
* **コスト超過**：**トークン制限**、要約圧縮、キャッシュ、低コストモデル併用

---

## 18. テスト方針

* **単体**：各エージェントの**slot-filling**/tool呼び出し
* **結合**：ルーター→専門エージェント→社内APIモック
* **回帰**：代表30プロンプトの**ゴール達成率**を監視
* **セキュリティ**：DLPユニット/ペネトレーション（WAFルール含む）
* **データ**：BigQuery到達率/スキーマ検証

---

## 19. 運用 / 権限

* **最小権限IAM**ロール（サービス別サービスアカウント）
* 秘密は**Secret Manager**、KMSで暗号化
* **Runbook**：
  * 緊急停止手順
  * 手動ハンドオフ連絡網（PoCは Google Chat連携＋Firestore `tickets` コレクション起票）
  * モデルロールバック手順

---

## 20. ファイル/リポジトリ（例）

```
/apps/web/               # SPA (React/Vite)
/services/gateway/       # APIエッジ（Cloud Run）※認証/IAP連携
/services/router/        # エージェントルーター
/services/agent-lt/      # 紛失盗難エージェント
/services/agent-cl/      # 枠増額エージェント
/shared/prompts/         # プロンプト/ポリシー (versioned)
/shared/lib/             # 共通ライブラリ
/shared/config/          # ルーティング設定等
/infra/terraform/        # GCP IaC
/analytics/bq/           # BQスキーマ/DDL, Looker Studio 定義
/docs/                   # 運用Runbook, RELEASE_NOTES ほか
/tests/                  # 負荷テスト等
```

---

## 付録A：BigQuery DDL（PoC最小）

```sql
CREATE SCHEMA IF NOT EXISTS `analytics` OPTIONS(location="asia-northeast1");

CREATE TABLE IF NOT EXISTS `analytics.conversation_events` (
  ts TIMESTAMP,
  session_id STRING,
  user_id STRING,
  role STRING,                 -- 'user'|'assistant'|'system'
  text STRING,
  intent STRING,
  agent STRING,
  latency_ms INT64,
  model_version STRING,
  tokens_prompt INT64,
  tokens_output INT64,
  redaction_flags ARRAY<STRING>,
  error_code STRING
) PARTITION BY DATE(ts) CLUSTER BY session_id, agent;

CREATE TABLE IF NOT EXISTS `analytics.agent_actions` (
  ts TIMESTAMP,
  session_id STRING,
  agent STRING,
  action_name STRING,
  request STRING,
  response STRING,
  status STRING
) PARTITION BY DATE(ts) CLUSTER BY session_id, agent;
```

---

## 付録B：プロンプト契約（要旨）

* **System**: 役割・禁止事項・安全方針
* **Developer**: 入出力スキーマ、ツール使用契約、**仕様外は質問**
* **User**: 実ユーザー発話
* **出力**：**安全・簡潔・行動可能**、機密やPANは発話/出力しない

---

## 付録C：決定事項（PoC前提）

* **リージョン**: `asia-northeast1`（東京）
* **認証**: Identity Platform（OAuth2/PKCE）、匿名セッション許可（昇格でログイン）
* **API公開**: API Gateway越し参照。クライアント認証はCloud Run IAM（OIDC）
* **セッション/状態**: Firestore（TTL=24h、最大72hまで延長）
* **モデル**: ルーター=Gemini 2.5 Flash、応答=Gemini 2.5 Pro、埋め込み=text-embedding-004
* **ストリーミング**: SSE（Server-Sent Events）
* **DLP**: 入力直後・出力直前・保存前の三段適用。PANは全面禁止、検出時は即遮断
* **BigQuery**: データセット `analytics`（location=`asia-northeast1`）、保持180日
* **ログ経路**: アプリ→Pub/Sub→Dataflow→BigQuery（DLQ有）
* **ルーティング**: 信頼度しきい値0.60、下回りはClarify/FAQ/人手
* **セキュリティ**: Cloud Armor（WAF）、reCAPTCHA Enterprise（action=`chat_submit`、スコア0.7）

---

**バージョン**: 1.0（PoC版）  
**最終更新**: 2025-10-03


