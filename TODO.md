# TODO: カード会社向け 汎用AIエージェント PoC 実装タスク

各タスクは10〜20分目安で実施可能な単位に分割しています。

---

## タスク一覧

### 1. モノレポ初期化とディレクトリ作成

- **目的**: 最低限の構成を用意
- **完了条件**: `apps/`, `services/`, `shared/`, `infra/`, `analytics/`, `docs/` が揃う
- **変更ファイル**: ルート配下、`README.md`
- **手順**: ツリー作成 → READMEへ起動/ビルド記載
- **リスク/ロールバック**: なし／削除で戻す
- **所要時間**: 10分

---

### 2. Terraformブートストラップ（API有効化）

- **目的**: GCP基盤の最小構築
- **完了条件**: `infra/terraform` に雛形＋`plan`成功
- **変更ファイル**: `main.tf`, `providers.tf`, `variables.tf`
- **手順**: Run/BQ/PubSub/DLP/Recaptcha/Logging 有効化
- **リスク/ロールバック**: 権限不足／`destroy`で巻き戻し
- **所要時間**: 20分

---

### 3. BigQueryデータセット/DDL投入

- **目的**: 解析スキーマ確定
- **完了条件**: `analytics` DS作成、2テーブル作成
- **変更ファイル**: `analytics/bq/ddl.sql`, `docs/analytics.md`
- **手順**: DDL作成 → 適用手順記載
- **リスク/ロールバック**: 誤DDL／再作成
- **所要時間**: 15分

---

### 4. Pub/Subトピック/サブスクリプション/DLQ

- **目的**: ログ受け取り経路
- **完了条件**: topics `events.conversation`, `events.agent_action` とDLQ
- **変更ファイル**: `infra/terraform/modules/pubsub/*.tf`
- **手順**: トピック/サブスクリプション/DLQ定義
- **リスク/ロールバック**: ロス／DLQ再送
- **所要時間**: 15分

---

### 5. Dataflow（Pub/Sub→BQ Storage Write）

- **目的**: 到達保証のストリーミング
- **完了条件**: テンプレ/Job手順化
- **変更ファイル**: `infra/terraform/modules/dataflow/*.tf`, `docs/analytics.md`
- **手順**: 入力/出力設定 → 起動
- **リスク/ロールバック**: スキーマ不整合／停止→修正
- **所要時間**: 20分

---

### 6. Cloud DLPテンプレ（Inspect/DeID）

- **目的**: 入出力/保存前DLPの標準化
- **完了条件**: InfoType/likelihood/置換設定
- **変更ファイル**: `infra/terraform/modules/dlp/*.tf`
- **手順**: テンプレ作成 → ID配布
- **リスク/ロールバック**: 過剰/過少マスク／改訂
- **所要時間**: 20分

---

### 7. Identity Platform設定（PKCE）

- **目的**: 匿名→昇格ログイン
- **完了条件**: OIDC/Emailなど有効、リダイレクトURI登録
- **変更ファイル**: `infra/terraform/modules/identity_platform/*.tf`, `docs/auth.md`
- **手順**: Provider設定 → ローカル検証
- **リスク/ロールバック**: ログイン不可／設定見直し
- **所要時間**: 15分

---

### 8. reCAPTCHA Enterprise導入

- **目的**: ボット対策
- **完了条件**: action=`chat_submit` 検証OK、低スコア時チャレンジ
- **変更ファイル**: `apps/web/src/lib/recaptcha.ts`, `services/gateway/src/middleware/recaptcha.ts`
- **手順**: サイトキー設定 → 検証API
- **リスク/ロールバック**: 誤検知／閾値調整
- **所要時間**: 15分

---

### 9. Cloud Armor WAF/RateLimit

- **目的**: 入口防御
- **完了条件**: 主要ルール適用
- **変更ファイル**: `infra/terraform/modules/armor/*.tf`
- **手順**: ポリシー作成 → Runに紐付け
- **リスク/ロールバック**: 誤ブロック／段階緩和
- **所要時間**: 15分

---

### 10. SPA雛形＋SSEクライアント

- **目的**: ストリーミングUI
- **完了条件**: 入力 → SSE表示まで
- **変更ファイル**: `apps/web/src/App.tsx`, `apps/web/src/lib/sse.ts`
- **手順**: 入力/同意/セッションID → SSE購読
- **リスク/ロールバック**: CORS/SSE切断／リトライ
- **所要時間**: 20分

---

### 11. Gateway（DLP前/後処理＋SSEプロキシ）

- **目的**: 認証/recaptcha/DLPの入口
- **完了条件**: `/api/chat`, `/api/session`, `/api/feedback`
- **変更ファイル**: `services/gateway/src/*.ts`
- **手順**: IDトークン検証 → DLP → ルーター → SSE転送
- **リスク/ロールバック**: レイテンシ増／一時的にDLPバイパスで切替検証
- **所要時間**: 20分

---

### 12. ルーター（LLM分類＋ポリシー）

- **目的**: 意図/スロット抽出 → ディスパッチ
- **完了条件**: YAML読込・0.60しきい値・Clarify/FAQフォールバック
- **変更ファイル**: `services/router/src/*.ts`, `shared/config/routing.yaml`, `shared/prompts/router.prompt.md`
- **手順**: Vertex呼出 → 判定 → エージェント選択
- **リスク/ロールバック**: 誤分類／規則優先で回避
- **所要時間**: 20分

---

### 13. 紛失盗難エージェント雛形

- **目的**: 停止/再発行起票（社内発番ID提示）
- **完了条件**: `freeze_card`, `create_reissue_ticket` モック+受付ID表示
- **変更ファイル**: `services/agent-lt/src/**/*`
- **手順**: 契約I/Oで応答/アクション整形
- **リスク/ロールバック**: 実API未整合／モックで隔離
- **所要時間**: 20分

---

### 14. 枠増額エージェント雛形

- **目的**: 種別/額/期間/連絡先の充填 → 審査ハンドオフ
- **完了条件**: `get_scoring_factors`, `submit_limit_request` モック
- **変更ファイル**: `services/agent-cl/src/**/*`
- **手順**: 必須スロット確定 → SLA提示
- **リスク/ロールバック**: 入力不足／確認強化
- **所要時間**: 20分

---

### 15. API Gatewayクライアント共通化

- **目的**: 参照/起票APIの呼び出し統一
- **完了条件**: 署名IDトークン(aud=API GW)付与、リトライ/CB
- **変更ファイル**: `shared/lib/apiGatewayClient.ts`
- **手順**: Fetchラッパー実装
- **リスク/ロールバック**: 認証失敗／一時スタブ
- **所要時間**: 15分

---

### 16. BigQueryロガー（Pub/Sub発行）

- **目的**: 非同期で到達保証
- **完了条件**: `conversation_events`/`agent_actions` 発行
- **変更ファイル**: `shared/lib/logger.ts`
- **手順**: スキーマ化 → Pub/Sub送信
- **リスク/ロールバック**: ロス／DLQ確認
- **所要時間**: 15分

---

### 17. FirestoreセッションTTL延長ロジック

- **目的**: 最終アクセスで最大72hまで延長
- **完了条件**: `expires_at` 更新とOps画面で残存表示
- **変更ファイル**: `services/gateway/src/session.ts`, `apps/web/src/components/SessionInfo.tsx`
- **手順**: 操作時にupdate
- **リスク/ロールバック**: 伸びっぱなし／上限ガード
- **所要時間**: 15分

---

### 18. ABロールアウト（全体/intent上書き）

- **目的**: 段階配分
- **完了条件**: `rollout_pct` とintent別上書き対応
- **変更ファイル**: `services/router/src/rollout.ts`
- **手順**: セッションハッシュで一貫配分
- **リスク/ロールバック**: 偏り／種変更
- **所要時間**: 10分

---

### 19. DLPユニットテスト

- **目的**: 未マスクPII 0件
- **完了条件**: 代表PII疑似データで合格
- **変更ファイル**: `services/gateway/test/dlp.spec.ts`
- **手順**: 入力/出力/保存前の3段検証
- **リスク/ロールバック**: 偽陰性／InfoType追加
- **所要時間**: 15分

---

### 20. ルーティング精度オフライン評価

- **目的**: 初期精度の可視化
- **完了条件**: 30プロンプトで混同行列
- **変更ファイル**: `services/router/scripts/eval.ts`, `analytics/bq/eval_view.sql`
- **手順**: 推論 → 指標算出
- **リスク/ロールバック**: 偏り／サンプル改善
- **所要時間**: 20分

---

### 21. Runbook（緊急停止/手動ハンドオフ）

- **目的**: 障害即応
- **完了条件**: 手順/連絡網/ロールバック
- **変更ファイル**: `docs/runbook.md`
- **手順**: 文書化
- **リスク/ロールバック**: 陳腐化／定期見直し
- **所要時間**: 10分

---

### 22. Cloud Run サービスIaC/最小デプロイ

- **目的**: 起動確認
- **完了条件**: `gateway/router/agent-lt/agent-cl` 起動
- **変更ファイル**: `infra/terraform/modules/run/*.tf`, 各`service.yaml`
- **手順**: SA/IAM/Env/デプロイ
- **リスク/ロールバック**: ロール不足／付与
- **所要時間**: 20分

---

### 23. CI（単体/結合）

- **目的**: 回帰線
- **完了条件**: CIで主要経路合格
- **変更ファイル**: `.github/workflows/ci.yaml` or Cloud Build
- **手順**: モック注入 → CI実行
- **リスク/ロールバック**: フレーク／リトライ
- **所要時間**: 20分

---

### 24. フィードバックAPI→BQ集約

- **目的**: CSAT/CESの基盤
- **完了条件**: `/api/feedback` → Pub/Sub → BQ
- **変更ファイル**: `services/gateway/src/feedback.ts`, `analytics/bq/ddl.sql`
- **手順**: 入力検証 → 発行
- **リスク/ロールバック**: スパム／recaptcha併用
- **所要時間**: 10分

---

### 25. 障害ハンドオフ（Firestore tickets + Chat）

- **目的**: 未解決の引継ぎ
- **完了条件**: `tickets` 起票と通知
- **変更ファイル**: `services/router/src/handoff.ts`, `docs/ops-chat.md`
- **手順**: 連携設定 → 通知
- **リスク/ロールバック**: 二重起票／冪等キー
- **所要時間**: 15分

---

### 26. 料金監視/予算アラート

- **目的**: コスト検知
- **完了条件**: 予算通知設定
- **変更ファイル**: `infra/terraform/modules/billing/*.tf`
- **手順**: 閾値/通知先設定
- **リスク/ロールバック**: ノイズ／調整
- **所要時間**: 10分

---

### 27. 非機能（SSE開始p95計測）

- **目的**: p95<2.5s達成
- **完了条件**: 負荷下レポート
- **変更ファイル**: `docs/perf-test.md`, `tests/load/*.yaml`
- **手順**: k6等で計測
- **リスク/ロールバック**: 遅延／スロットリング
- **所要時間**: 20分

---

## タスク進行チェックリスト

- [ ] 1. モノレポ初期化とディレクトリ作成
- [ ] 2. Terraformブートストラップ（API有効化）
- [ ] 3. BigQueryデータセット/DDL投入
- [ ] 4. Pub/Subトピック/サブスクリプション/DLQ
- [ ] 5. Dataflow（Pub/Sub→BQ Storage Write）
- [ ] 6. Cloud DLPテンプレ（Inspect/DeID）
- [ ] 7. Identity Platform設定（PKCE）
- [ ] 8. reCAPTCHA Enterprise導入
- [ ] 9. Cloud Armor WAF/RateLimit
- [ ] 10. SPA雛形＋SSEクライアント
- [ ] 11. Gateway（DLP前/後処理＋SSEプロキシ）
- [ ] 12. ルーター（LLM分類＋ポリシー）
- [ ] 13. 紛失盗難エージェント雛形
- [ ] 14. 枠増額エージェント雛形
- [ ] 15. API Gatewayクライアント共通化
- [ ] 16. BigQueryロガー（Pub/Sub発行）
- [ ] 17. FirestoreセッションTTL延長ロジック
- [ ] 18. ABロールアウト（全体/intent上書き）
- [ ] 19. DLPユニットテスト
- [ ] 20. ルーティング精度オフライン評価
- [ ] 21. Runbook（緊急停止/手動ハンドオフ）
- [ ] 22. Cloud Run サービスIaC/最小デプロイ
- [ ] 23. CI（単体/結合）
- [ ] 24. フィードバックAPI→BQ集約
- [ ] 25. 障害ハンドオフ（Firestore tickets + Chat）
- [ ] 26. 料金監視/予算アラート
- [ ] 27. 非機能（SSE開始p95計測）

---

**バージョン**: 1.0（PoC版）  
**最終更新**: 2025-10-03


