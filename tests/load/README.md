# 負荷テスト

このディレクトリには負荷テストスクリプトを配置します。

詳細は `/docs/perf-test.md` を参照してください。

## 実行方法

```bash
# k6のインストール
brew install k6  # macOS

# テスト実行
k6 run basic-latency.js --env BASE_URL=https://your-gateway.run.app
```


