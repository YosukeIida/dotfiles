#!/usr/bin/env bash
set -u
command -v launchctl >/dev/null 2>&1 || exit 0
launchctl managername >/dev/null 2>&1 && exit 0
sid=$(grep -o '"session_id" *: *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
sid=${sid:-<セッションID>}
msg="この端末は，終了したログインセッションに属している（launchctl managername が失敗する）．WindowServerの停止などで再ログインする前から動いていた端末で，ssh（git push）・keychain・ユーザー情報の問い合わせなど，OSのサービスを使う操作が失敗する．最初の返答の冒頭でuserにこのことを伝え，新しい端末（Herdr appなら新しいタブ）でこのセッションを再開するよう勧めること（Claude Codeは claude --resume ${sid}，Codexは codex resume ${sid}）．"
printf '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$msg"
