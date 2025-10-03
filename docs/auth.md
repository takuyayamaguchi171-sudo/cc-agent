# 認証・認可ドキュメント

**バージョン**: 1.0  
**最終更新**: 2025-10-03

---

## 概要

AIエージェントシステムの認証・認可は以下の3層で構成されています：

1. **会員認証**: Identity Platform（匿名→ログイン昇格対応）
2. **サービス間認証**: Cloud Run IAM + IDトークン（OIDC）
3. **外部API認証**: API Gateway経由（OAuth 2.0 / PKCE）

---

## 1. 会員認証（Identity Platform）

### 認証フロー

#### 匿名セッション（初回アクセス）

```
User → [SPA] → Identity Platform (Anonymous Sign-in)
                     ↓
                [Firebase ID Token]
                     ↓
                [Gateway] → Firestore (sessions)
```

**実装例（SPA）**:

```typescript
import { getAuth, signInAnonymously } from 'firebase/auth';

const auth = getAuth();
const userCredential = await signInAnonymously(auth);
const idToken = await userCredential.user.getIdToken();

// セッションID生成
const sessionId = generateSessionId();

// GatewayにIDトークンとセッションIDを送信
fetch('/api/session', {
  method: 'POST',
  headers: {
    'Authorization': `Bearer ${idToken}`,
    'Content-Type': 'application/json'
  },
  body: JSON.stringify({ sessionId })
});
```

#### ログイン昇格（認証必須操作時）

```
User → [SPA] → Identity Platform (Email/Password or OIDC)
                     ↓
                [Firebase ID Token (authenticated)]
                     ↓
                [Gateway] → Firestore (sessions update)
                           同じsession_idでuser_idを追加
```

**実装例（SPA）**:

```typescript
import { getAuth, signInWithEmailAndPassword } from 'firebase/auth';

// 既存の匿名セッションを保持したままログイン
const auth = getAuth();
const userCredential = await signInWithEmailAndPassword(
  auth,
  email,
  password
);

// 新しいIDトークン取得
const idToken = await userCredential.user.getIdToken();

// 同じsessionIdでセッション更新
fetch('/api/session/upgrade', {
  method: 'POST',
  headers: {
    'Authorization': `Bearer ${idToken}`,
    'Content-Type': 'application/json'
  },
  body: JSON.stringify({ sessionId })
});
```

**Gateway側の処理**:

```typescript
// IDトークン検証
import { getAuth } from 'firebase-admin/auth';

const auth = getAuth();
const decodedToken = await auth.verifyIdToken(idToken);

// Firestoreのセッションを更新
await db.collection('sessions').doc(sessionId).update({
  user_id: decodedToken.uid,
  claims: {
    email: decodedToken.email,
    email_verified: decodedToken.email_verified
  },
  updated_at: FieldValue.serverTimestamp()
});
```

### Identity Platform 設定

#### プロバイダー設定

**Email/Password**:
- 有効化: ✅
- メール確認: 推奨（PoC では任意）

**Google OAuth**（将来拡張）:
- Client ID/Secret: Secret Manager保管
- Redirect URI: `https://your-domain.com/__/auth/handler`

**設定例（Terraform）**:

```hcl
resource "google_identity_platform_config" "default" {
  project = var.project_id
  
  sign_in {
    allow_duplicate_emails = false
    
    email {
      enabled           = true
      password_required = true
    }
    
    anonymous {
      enabled = true
    }
  }
  
  authorized_domains = [
    "localhost",
    "ccai-dev.web.app",
    "ccai-stg.web.app",
    "ccai-prd.web.app"
  ]
}
```

---

## 2. サービス間認証（Cloud Run IAM）

### 認証フロー

```
[Gateway] → [Router]
     ↓          ↑
  IDトークン取得  IAM検証
  (aud=Router URL)
```

**実装例（Gateway → Router）**:

```typescript
import { GoogleAuth } from 'google-auth-library';

const auth = new GoogleAuth();

// RouterのサービスアカウントでIDトークン取得
const client = await auth.getIdTokenClient(routerServiceUrl);
const idToken = await client.idTokenProvider.fetchIdToken(routerServiceUrl);

// Router呼び出し
const response = await fetch(routerServiceUrl + '/classify', {
  method: 'POST',
  headers: {
    'Authorization': `Bearer ${idToken}`,
    'Content-Type': 'application/json'
  },
  body: JSON.stringify({ utterance, sessionId })
});
```

**Router側の検証**:

```typescript
import { OAuth2Client } from 'google-auth-library';

const client = new OAuth2Client();

// IDトークン検証
const ticket = await client.verifyIdToken({
  idToken: req.headers.authorization?.split(' ')[1],
  audience: process.env.ROUTER_SERVICE_URL  // aud確認
});

const payload = ticket.getPayload();
// payload.email がサービスアカウント
```

### IAMポリシー設定

**Terraform例**:

```hcl
# Gatewayのサービスアカウント
resource "google_service_account" "gateway" {
  account_id   = "gateway-sa"
  display_name = "Gateway Service Account"
}

# RouterをGatewayから呼び出し可能にする
resource "google_cloud_run_service_iam_member" "gateway_to_router" {
  service  = google_cloud_run_service.router.name
  location = google_cloud_run_service.router.location
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.gateway.email}"
}
```

---

## 3. 外部API認証（API Gateway）

### 既存会員APIへのアクセス

```
[Agent] → [API Gateway] → [社内API]
    ↓           ↑
 IDトークン  JWT検証/スコープ確認
```

**実装例（Agent → API Gateway）**:

```typescript
import { GoogleAuth } from 'google-auth-library';

const auth = new GoogleAuth();
const apiGatewayUrl = process.env.API_GATEWAY_URL;

// API Gateway用のIDトークン取得
const client = await auth.getIdTokenClient(apiGatewayUrl);
const idToken = await client.idTokenProvider.fetchIdToken(apiGatewayUrl);

// 会員情報取得
const response = await fetch(`${apiGatewayUrl}/customers/${userId}`, {
  method: 'GET',
  headers: {
    'Authorization': `Bearer ${idToken}`
  }
});

const customerProfile = await response.json();
```

### API Gateway 設定

**OpenAPI定義例**:

```yaml
swagger: '2.0'
info:
  title: Internal Customer API
  version: 1.0.0
host: api-gateway.example.com
schemes:
  - https

security:
  - firebase: []

securityDefinitions:
  firebase:
    authorizationUrl: ""
    flow: "implicit"
    type: "oauth2"
    x-google-issuer: "https://securetoken.google.com/${PROJECT_ID}"
    x-google-jwks_uri: "https://www.googleapis.com/service_accounts/v1/metadata/x509/securetoken@system.gserviceaccount.com"
    x-google-audiences: "${PROJECT_ID}"

paths:
  /customers/{userId}:
    get:
      summary: Get customer profile
      parameters:
        - name: userId
          in: path
          required: true
          type: string
      responses:
        200:
          description: Success
          schema:
            $ref: '#/definitions/CustomerProfile'
```

---

## 4. セキュリティベストプラクティス

### IDトークンの取り扱い

- ✅ トークンはメモリ上のみ保持、ログに出力しない
- ✅ 有効期限（1時間）を確認し、期限切れは再取得
- ✅ HTTPS通信のみ（Cloud Runは自動的にHTTPS）

### サービスアカウント権限

**最小権限の原則**:

| サービス | 必要な権限 |
|---------|-----------|
| Gateway | `run.invoker` (Router, Agent-LT, Agent-CL) |
| Router  | `run.invoker` (Agent-LT, Agent-CL) |
| Agent-LT | `apigateway.invoker` (社内API) |
| Agent-CL | `apigateway.invoker` (社内API) |
| All     | `pubsub.publisher` (イベントログ), `datastore.user` (Firestore) |

**Terraform例**:

```hcl
resource "google_project_iam_member" "gateway_pubsub" {
  project = var.project_id
  role    = "roles/pubsub.publisher"
  member  = "serviceAccount:${google_service_account.gateway.email}"
}

resource "google_project_iam_member" "gateway_firestore" {
  project = var.project_id
  role    = "roles/datastore.user"
  member  = "serviceAccount:${google_service_account.gateway.email}"
}
```

### Secret Manager使用

**保管対象**:
- API Gateway のエンドポイントURL
- reCAPTCHA Secret Key
- 外部連携用のAPIキー（将来）

**取得例**:

```typescript
import { SecretManagerServiceClient } from '@google-cloud/secret-manager';

const client = new SecretManagerServiceClient();

async function getSecret(secretName: string): Promise<string> {
  const [version] = await client.accessSecretVersion({
    name: `projects/${PROJECT_ID}/secrets/${secretName}/versions/latest`
  });
  return version.payload?.data?.toString() || '';
}

const recaptchaSecretKey = await getSecret('recaptcha-secret-key');
```

---

## 5. 認証エラー処理

### エラーコード

| コード | 説明 | 対処法 |
|-------|------|-------|
| `401 Unauthorized` | IDトークン未提供または無効 | 再ログイン |
| `403 Forbidden` | 権限不足 | 必要な操作に認証が必要 |
| `440 Login Timeout` | セッション期限切れ | 再ログイン |

### ユーザー向けエラーメッセージ

```typescript
switch (errorCode) {
  case 401:
    return "ログインセッションが無効です。再度ログインしてください。";
  case 403:
    return "この操作にはログインが必要です。";
  case 440:
    return "セッションの有効期限が切れました。再度ログインしてください。";
  default:
    return "認証エラーが発生しました。";
}
```

---

## 6. テスト

### 単体テスト

**IDトークン検証のモック**:

```typescript
import { jest } from '@jest/globals';

jest.mock('firebase-admin/auth', () => ({
  getAuth: () => ({
    verifyIdToken: jest.fn().mockResolvedValue({
      uid: 'test-user-id',
      email: 'test@example.com',
      email_verified: true
    })
  })
}));
```

### 結合テスト

**実際のIDトークンを使用**:

```bash
# Test用のIDトークン取得
firebase emulators:start --only auth
# → ローカルエミュレータでテスト
```

---

## 7. モニタリング

### Cloud Audit Logs

**記録されるイベント**:
- Identity Platform ログイン/ログアウト
- サービス間呼び出し（Cloud Run IAM）
- API Gateway アクセス

**確認方法**:

```bash
gcloud logging read "protoPayload.serviceName=identitytoolkit.googleapis.com" \
  --limit 50 --format json
```

---

**担当**: セキュリティチーム  
**レビュー周期**: 四半期ごと  
**次回レビュー**: 2026-01-03


