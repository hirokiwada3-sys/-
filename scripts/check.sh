#!/usr/bin/env bash
#
# 変更後の自動確認スクリプト。
# プロジェクトの種別を自動判定して、使える確認だけを実行する。
#
#   - package.json があれば   : lint / build / test のうち定義済みのものを実行
#   - pyproject.toml か
#     requirements.txt があれば: ruff / pytest を実行
#   - どちらも無ければ         : 何もせず成功で終了
#
# 使い方: ./scripts/check.sh
#
set -uo pipefail

# リポジトリのルートへ移動（どこから呼ばれても動くように）
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FAILED=0
RAN_SOMETHING=0

info()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
skip()  { printf '\033[0;90m--- スキップ: %s\033[0m\n' "$*"; }
ok()    { printf '\033[0;32m[OK]\033[0m %s\n' "$*"; }
fail()  { printf '\033[0;31m[NG]\033[0m %s\n' "$*"; }

# コマンドを実行し、結果を記録する
run_step() {
  local label="$1"
  shift
  info "$label: $*"
  RAN_SOMETHING=1
  if "$@"; then
    ok "$label"
  else
    fail "$label（終了コード $?）"
    FAILED=1
  fi
}

has() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------------------
# Node / JavaScript / TypeScript
# ---------------------------------------------------------------------------
if [ -f package.json ]; then
  info "package.json を検出しました"

  # パッケージマネージャを lock ファイルから判定
  if [ -f pnpm-lock.yaml ] && has pnpm; then
    PM=pnpm
  elif [ -f yarn.lock ] && has yarn; then
    PM=yarn
  elif [ -f bun.lockb ] && has bun; then
    PM=bun
  elif has npm; then
    PM=npm
  else
    PM=""
    skip "npm / pnpm / yarn / bun が見つからないため Node の確認をスキップします"
  fi

  if [ -n "$PM" ]; then
    # package.json の scripts に指定の名前が定義されているか調べる
    has_script() {
      if has node; then
        node -e '
          const fs = require("fs");
          let pkg = {};
          try { pkg = JSON.parse(fs.readFileSync("package.json", "utf8")); } catch (e) { process.exit(1); }
          process.exit((pkg.scripts && pkg.scripts[process.argv[1]]) ? 0 : 1);
        ' "$1"
      else
        # node が無い場合は簡易的に grep で判定
        grep -qE "\"$1\"[[:space:]]*:" package.json
      fi
    }

    for script in lint build test; do
      if has_script "$script"; then
        run_step "npm script: $script" "$PM" run "$script"
      else
        skip "package.json に \"$script\" が定義されていません"
      fi
    done
  fi
fi

# ---------------------------------------------------------------------------
# Python
# ---------------------------------------------------------------------------
if [ -f pyproject.toml ] || [ -f requirements.txt ]; then
  info "Python プロジェクトを検出しました"

  # ruff
  if has ruff; then
    run_step "ruff check" ruff check .
  elif has python3 && python3 -c "import ruff" >/dev/null 2>&1; then
    run_step "ruff check" python3 -m ruff check .
  else
    skip "ruff が見つかりません（pip install ruff で導入できます）"
  fi

  # pytest
  if has pytest; then
    run_step "pytest" pytest
  elif has python3 && python3 -c "import pytest" >/dev/null 2>&1; then
    run_step "pytest" python3 -m pytest
  else
    skip "pytest が見つかりません（pip install pytest で導入できます）"
  fi
fi

# ---------------------------------------------------------------------------
# 結果
# ---------------------------------------------------------------------------
echo
if [ "$RAN_SOMETHING" -eq 0 ]; then
  ok "実行できる確認が見つかりませんでした（何もせず成功として終了します）"
  exit 0
fi

if [ "$FAILED" -ne 0 ]; then
  fail "確認に失敗しました。修正してから再実行してください。"
  exit 1
fi

ok "すべての確認に成功しました。"
exit 0
