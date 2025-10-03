# Google Chat 連携ドキュメント

**バージョン**: 1.0  
**最終更新**: 2025-10-03

---

## 概要

AIエージェントシステムでは、障害発生時やユーザーの人手ハンドオフ時にGoogle Chat（旧Hangouts Chat）へ自動通知を行います。

---

## Google Chat Space

### 運用チャネル

**Space名**: `AI Agent Operations`

**メンバー**:
- オンコールエンジニア
- SREチーム
- プロダクトオーナー

**用途**:
- システムアラート通知
- 人手ハンドオフ起票通知
- デプロイ通知

---

## Webhook設定

### Webhook URLの取得

1. Google Chat Spaceを開く
2. Space名の横の「⋮」→「Apps & integrations」
3. 「Add webhooks」
4. 名前: `AI Agent Notifier`、アバター: 任意
5. Webhook URLをコピー

### Secret Managerへ保存

```bash
export WEBHOOK_URL="https://chat.googleapis.com/v1/spaces/..."

# Secret Manager に保存
echo -n "${WEBHOOK_URL}" | gcloud secrets create google-chat-webhook \
  --data-file=- \
  --replication-policy=automatic \
  --project=${PROJECT_ID}

# サービスアカウントにアクセス権限付与
gcloud secrets add-iam-policy-binding google-chat-webhook \
  --member="serviceAccount:router-sa@${PROJECT_ID}.iam.gserviceaccount.com" \
  --role="roles/secretmanager.secretAccessor" \
  --project=${PROJECT_ID}
```

---

## 通知メッセージ形式

### 人手ハンドオフ通知

**トリガー**: ルーターが `handoff` を返した場合

**メッセージ例**:

```json
{
  "text": "🎫 新規チケット: TKT-2025-123456\n\n理由: 意図分類の信頼度が低い (0.45)\nセッションID: sess_abc123\nユーザーID: user_xyz\n\n最後の発話:\n「カードについて教えて」\n\n対応:\n- Firestoreで詳細確認\n- ユーザーに電話/メールで連絡",
  "cards": [
    {
      "header": {
        "title": "🎫 新規チケット",
        "subtitle": "TKT-2025-123456",
        "imageUrl": "https://example.com/icon.png"
      },
      "sections": [
        {
          "widgets": [
            {
              "keyValue": {
                "topLabel": "理由",
                "content": "意図分類の信頼度が低い (0.45)"
              }
            },
            {
              "keyValue": {
                "topLabel": "セッションID",
                "content": "sess_abc123"
              }
            },
            {
              "keyValue": {
                "topLabel": "ユーザーID",
                "content": "user_xyz"
              }
            },
            {
              "textParagraph": {
                "text": "<b>最後の発話:</b><br>「カードについて教えて」"
              }
            },
            {
              "buttons": [
                {
                  "textButton": {
                    "text": "Firestoreで確認",
                    "onClick": {
                      "openLink": {
                        "url": "https://console.cloud.google.com/firestore/data/tickets/TKT-2025-123456"
                      }
                    }
                  }
                },
                {
                  "textButton": {
                    "text": "BigQueryで会話履歴",
                    "onClick": {
                      "openLink": {
                        "url": "https://console.cloud.google.com/bigquery?..."
                      }
                    }
                  }
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

### 障害通知

**トリガー**: Cloud Monitoring アラート

**メッセージ例**:

```json
{
  "text": "🚨 [P1] Gateway レイテンシ超過\n\np95レイテンシが2.5秒を超えました（現在: 4.2秒）\n\n影響範囲: 全ユーザー\n開始時刻: 2025-10-03 14:30:00\n\nダッシュボード: https://console.cloud.google.com/monitoring/...",
  "cards": [
    {
      "header": {
        "title": "🚨 アラート: Gateway レイテンシ超過",
        "subtitle": "P1 - High",
        "imageUrl": "https://example.com/alert-icon.png"
      },
      "sections": [
        {
          "widgets": [
            {
              "keyValue": {
                "topLabel": "サービス",
                "content": "Gateway",
                "icon": "CLOCK"
              }
            },
            {
              "keyValue": {
                "topLabel": "現在のp95",
                "content": "4.2秒",
                "contentMultiline": false
              }
            },
            {
              "keyValue": {
                "topLabel": "SLO",
                "content": "< 2.5秒"
              }
            },
            {
              "buttons": [
                {
                  "textButton": {
                    "text": "ダッシュボード",
                    "onClick": {
                      "openLink": {
                        "url": "https://console.cloud.google.com/monitoring/..."
                      }
                    }
                  }
                },
                {
                  "textButton": {
                    "text": "Runbook",
                    "onClick": {
                      "openLink": {
                        "url": "https://github.com/your-org/cc-agent/blob/main/docs/runbook.md"
                      }
                    }
                  }
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

---

## 実装例

### Node.js (TypeScript)

```typescript
import { SecretManagerServiceClient } from '@google-cloud/secret-manager';

interface ChatMessage {
  text: string;
  cards?: any[];
}

async function sendChatNotification(message: ChatMessage): Promise<void> {
  // Secret Manager から Webhook URL取得
  const client = new SecretManagerServiceClient();
  const [version] = await client.accessSecretVersion({
    name: `projects/${process.env.PROJECT_ID}/secrets/google-chat-webhook/versions/latest`,
  });
  const webhookUrl = version.payload?.data?.toString();

  if (!webhookUrl) {
    throw new Error('Google Chat webhook URL not found');
  }

  // Webhook呼び出し
  const response = await fetch(webhookUrl, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json; charset=UTF-8',
    },
    body: JSON.stringify(message),
  });

  if (!response.ok) {
    throw new Error(`Failed to send notification: ${response.statusText}`);
  }
}

// 使用例: 人手ハンドオフ
async function notifyHandoff(ticketId: string, sessionId: string, reason: string) {
  await sendChatNotification({
    text: `🎫 新規チケット: ${ticketId}\n\n理由: ${reason}\nセッションID: ${sessionId}`,
    cards: [
      {
        header: {
          title: '🎫 新規チケット',
          subtitle: ticketId,
        },
        sections: [
          {
            widgets: [
              {
                keyValue: {
                  topLabel: '理由',
                  content: reason,
                },
              },
              {
                buttons: [
                  {
                    textButton: {
                      text: 'Firestoreで確認',
                      onClick: {
                        openLink: {
                          url: `https://console.cloud.google.com/firestore/data/tickets/${ticketId}`,
                        },
                      },
                    },
                  },
                ],
              },
            ],
          },
        ],
      },
    ],
  });
}
```

---

## Cloud Monitoringとの連携

### Notification Channel作成

```bash
# Google Chat Webhook をNotification Channelとして登録
gcloud alpha monitoring channels create \
  --display-name="AI Agent Ops Chat" \
  --type=webhook_tokenauth \
  --channel-labels=url=${WEBHOOK_URL}
```

### アラートポリシーに追加

```hcl
resource "google_monitoring_alert_policy" "high_latency" {
  display_name = "Gateway High Latency"
  combiner     = "OR"
  
  conditions {
    display_name = "p95 > 2.5s"
    # ... 条件定義 ...
  }
  
  notification_channels = [
    google_monitoring_notification_channel.chat.name
  ]
}

resource "google_monitoring_notification_channel" "chat" {
  display_name = "AI Agent Ops Chat"
  type         = "webhook_tokenauth"
  
  labels = {
    url = var.google_chat_webhook_url
  }
  
  sensitive_labels {
    auth_token = var.google_chat_webhook_url
  }
}
```

---

## ベストプラクティス

### 1. メッセージの優先度

- 🚨 P0/P1: 即座に対応が必要
- ⚠️ P2: 監視が必要
- ℹ️ P3: 情報のみ

### 2. 通知頻度の制限

```typescript
// 同じチケットIDの重複通知を防ぐ
const notifiedTickets = new Set<string>();

function shouldNotify(ticketId: string): boolean {
  if (notifiedTickets.has(ticketId)) {
    return false;
  }
  notifiedTickets.add(ticketId);
  
  // 1時間後にクリア
  setTimeout(() => {
    notifiedTickets.delete(ticketId);
  }, 60 * 60 * 1000);
  
  return true;
}
```

### 3. リンクの活用

通知メッセージには必ず以下のリンクを含める:
- Firestore（チケット詳細）
- BigQuery（会話履歴）
- Cloud Logging（エラーログ）
- Runbook（対応手順）

---

## トラブルシューティング

### 通知が届かない

1. Webhook URLが正しいか確認
2. Secret Managerの権限確認
3. Google Chat Spaceにアプリが追加されているか確認

### 通知が遅延する

- Cloud Runのコールドスタート（min_instances=0の場合）
- Secret Managerのキャッシュを検討

---

**担当**: SREチーム  
**レビュー周期**: 四半期ごと  
**次回レビュー**: 2026-01-03


