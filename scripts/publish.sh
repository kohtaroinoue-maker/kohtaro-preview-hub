#!/bin/bash
# テストページを公開する: 個人情報チェック → noindex 確認 → commit/push → 公開URLに反映されるまで待つ
# 使い方: scripts/publish.sh <project> "<変更の一言>"
#   例: scripts/publish.sh yama-gear "ギア詳細に関連投稿を追加"
# 終了コード: 0=公開確認済み / 1=チェックで止めた / 2=反映を確認できなかった
set -euo pipefail

PROJECT="${1:?使い方: scripts/publish.sh <project> \"<変更の一言>\"}"
MSG="${2:-update preview}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE="https://kohtaroinoue-maker.github.io/kohtaro-preview-hub"
cd "$ROOT"

[ -d "$PROJECT" ] || { echo "❌ $PROJECT フォルダがありません"; exit 1; }

git pull -q --rebase --autostash

# 1. 個人情報・鍵のチェック（公開リポなので1件でも出たら止める）
PI='浩太郎|井上|kohtaro|kawase|川瀬|@gmail|@yahoo|@icloud|sk-[a-zA-Z0-9_-]{10,}|AIza[0-9A-Za-z_-]{20,}|ghp_[0-9A-Za-z]{20,}'
# リポ名と公開ドメインは URL として既に公開済みなので除外してから判定する
HITS=$(grep -rnE "$PI" "$PROJECT" | sed -E 's/kohtaro-preview-hub|kohtaroinoue-maker\.github\.io//g' | grep -E "$PI" || true)
if [ -n "$HITS" ]; then
  echo "$HITS"; echo "❌ 個人情報・鍵らしき文字列があります。伏せてからやり直してください"; exit 1
fi

# 2. noindex の確認（HTML すべて）
MISSING=$(grep -rLE 'name="robots" content="noindex' --include='*.html' "$PROJECT" || true)
if [ -n "$MISSING" ]; then
  echo "❌ noindex が入っていない HTML があります:"; echo "$MISSING"; exit 1
fi
echo "✅ 個人情報チェック・noindex OK"

# 2b. HTML の中の <script> の構文チェック（壊れた版を公開しない。実行はせず、読めるかだけ見る）
if command -v node >/dev/null; then
  for f in $(git status --porcelain -- "$PROJECT" | awk '{print $2}' | grep '\.html$' || true); do
    node -e '
      const f = process.argv[1], s = require("fs").readFileSync(f, "utf8");
      const code = [...s.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]).join("\n;\n");
      try { new (require("vm").Script)(code, { filename: f }); }
      catch (e) { console.error("❌ " + f + " の <script> が読めません: " + e.message); process.exit(1); }
    ' "$f" || exit 1
  done
  echo "✅ <script> の構文 OK"
fi

# 3. commit / push（このプロジェクトとハブ目次だけ）
git add -- "$PROJECT" index.html
if git diff --cached --quiet; then
  echo "ℹ️  変更なし（commit は作りません）"
  # 先に手でコミットしてあった物（1 件 1 コミットで入れた時など）は、ここで送る（2026-12-01 送られずに反映待ちで止まった）
  if [ -n "$(git log --oneline '@{u}..HEAD' 2>/dev/null)" ]; then git push -q; echo "✅ push（先にコミットしてあった物）: $(git log --oneline -1)"; fi
else
  git commit -q -m "feat($PROJECT): $MSG

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  git push -q
  echo "✅ push: $(git log --oneline -1)"
fi

# 4. 公開URLに反映されるまで待つ（変更したHTMLの中身が一致するまで）
FILES=$(git show --name-only --pretty=format: HEAD -- "$PROJECT" | grep '\.html$' || true)
[ -n "$FILES" ] || FILES=$(find "$PROJECT" -name 'index.html' -maxdepth 2 | head -1)
for f in $FILES; do
  url="$BASE/${f%index.html}"
  want=$(shasum "$f" | cut -c1-12)
  ok=""
  for i in $(seq 1 16); do
    got=$(curl -s "$BASE/$f?t=$(date +%s)" | shasum | cut -c1-12)
    if [ "$got" = "$want" ]; then ok=1; break; fi
    sleep 15
  done
  # スマホは最長 10 分前の版を出すことがあるので、渡す URL には時刻を付ける
  if [ -n "$ok" ]; then echo "🌐 反映済み: $url"; echo "📱 渡す URL: $url?v=$(date +%H%M)"; else echo "⚠️  4分待っても反映を確認できません: $url"; exit 2; fi
done
