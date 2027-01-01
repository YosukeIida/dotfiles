# herdr-app

Herdr app の自作の layout と、それが使う mod。darwin-switch が `install.sh` で `~/.config/herdr-app/` へコピーする。Herdr app 同梱の layout・mod（`main` など）には触れないので、Herdr app の中で `ctrl-shift-l`（`layout.switch`）で同梱のものと切り替えて使う。

編集はこの folder で行い、darwin-switch（または `./install.sh`）で反映する。`~/.config/herdr-app/` の側で編集した分は、次のコピーで上書きされる。

## layout

- `layouts/pasture.json`: 同梱の `main` を複製し、次の箇所を差し替えたもの。
  - 左の sidebar の上半分 `spaces` → `paddock`（project・worktree・agent・sub-agent の木）。下半分 `agents` → `agents-tree`
  - 右の panel の Files `files` → `activity` の `browse` の画面（Names・Contents の検索バーと、ファイルツリー。押したファイルを terminal の右の editor の pane で開く）
  - 右の panel に Tasks `tasks`（`activity` の `tasks` の画面）を足し，上のタブバー `tabs` → `tabs-tasks` にした
  - pane の見出し `pane` → `pane-id`

## 自作の mod

- `mods/confirm-close/`: cmd-w で、フォーカスしている pane を閉じる前にダイアログで確かめる。タブの pane が 1 つだけのときはタブを閉じる（iTerm2 と同じ）（Enter で閉じる、Esc でやめる。ダイアログが出ている間にもう一度 cmd-w を押すと、やめる）。同梱の `tab.close` は、space の最後のタブのときしか確かめない。`install.sh` が `keys.json` の `cmd-w` を、同梱の既定の `tab.close` のときだけ `mod.open:confirm-close` に替える。layout によらず効く

- `mods/agents-tree/`: 同梱の `agents`（0.1.13）の複製。別の agent が起動した agent でペインを持つもの（pstack-hc の子など）を、親の行の下に通常の行として字下げして並べ、上の階層には出さない（同梱の版は、親の下の木と自分の行の 2 回出す）。同じタブに agent が複数あるときは、各行にタブ名ではなく、hc の端末名、名前が無ければ agent のタイトルを出す。agent が自分の中で動かす sub-agent（Claude Code の Task tool）も、親の行の下に破線の枝と `sub` の表示で並べる（`hookSubs`・`hookRow`）。端末を持たないので、押しても何も開かない。動いている数と経過時間を見るための行である。paddock の hook が親の端末に付ける label `paddock.sub.<app>.<id>` を読む。hook は dotfiles の `claude/settings.json` に登録してある。行を押すと、親の Claude Code の画面をその sub-agent の会話に切り替える。要求のファイル（`~/.config/herdr-app/agent-view/<端末>.json`）を書き、親の pane を前面にし、`hc send` で `/herdr-agent-view` を打つ。受け側は Claude Code の plugin `herdr-agent-view`（`claude/local-marketplace/plugins/`、`enabledPlugins` の `herdr-agent-view@dotfiles-local`）で、`$.ui.view` を呼ぶ。切り替えた親の行を押すと main の画面に戻る（戻す要求は `agentId` なし）。同梱の版の更新は自動では入らないので、取り込むときは `cloned_from` の版との diff を読む

- `mods/pane-id/`: 同梱の `pane`（0.1.21）の複製．pane の上端の見出しに，hc の端末アドレス（`t1x5` など）を足しただけで，ほかは同梱のまま．アイコンは同梱の `mods/pane/` のものを使う．agent が文章で端末をアドレスで呼ぶので，画面と突き合わせるために出す．同じアドレスは `agents-tree` の各行にも出す（内部の sub-agent は端末を持たないので出さない）．同梱の版を取り込むときは `cloned_from` の版との diff を読む

- `mods/tabs-tasks/`: 同梱の `tabs`（0.1.21）の複製．右の panel を開くボタンに Tasks を足しただけで，ほかは同梱のまま（同梱の版は Files と Changes のボタンを固定で書いている）．同梱の版を取り込むときは `cloned_from` の版との diff を読む

### Tasks の画面（`activity` の `tasks`）

選んでいる space の repo の `backlog/` の task を，状態ごとの見出し（あなたの判断待ち・実装中・レビュー中・次に着手・完了）に縦に並べる．task は pstack-hc の親が書く（skill の `pstack-hc/references/backlog.md`）．worktree の space から見ても，repo の本体の `backlog/` を読む．

- 状態は backlog の申告をそのまま出す．各行の印は git と席から出す: `未統合 N`（統合先に無い commit の数），`統合済み・未承認`（レビュー中なのに統合先に入っている），`N分 新しい成果なし`（実装中・レビュー中で，commit が60分無い），`席が判断待ち`（担当の席が承認・質問で止まっている．この task は「あなたの判断待ち」に移る）．端末の done・idle から完了や脱線を推測しない
- 完了は既定で閉じ，直近7日の分だけ出す
- 行を押すと，panel の下半分に task の要点（description・notes の最後の 1 行・受け入れ条件・final summary）を出す．もう一度押すか × で閉じる．席の端末へはそこにあるボタンで移り，報告や task の全文は「根拠のファイル」から editor で開く．要点の書き方は skill の `pstack-hc/references/backlog.md` の「書き方」
- 席（pstack-hc の子）は，label `pstack-hc` と端末名（= 単位）で task に結び付ける
- 読めないとき（backlog の失敗・別の機体に届かない）は，最後に読んだ時刻を出し，件数を 0 にしない
- 状態を分ける処理は `tasks-data.js`（`herdr` に依存しない）．確認は `nix run nixpkgs#bun -- tests/tasks-data.test.mjs`

用語:

- **task**: backlog の 1 件．1 つの単位に 1 つで，label `unit:<単位>` を付ける．調べながら子の task に分けてよい
- **単位**: 1 件の仕事（worktree 1 つ）．pstack-hc の子の `--name`
- **統合済み**: 単位の branch に，作ったときより後の commit があり，それが統合先の branch に入っている
- **完了**（`Done`）: 親が検証の結果から取り込んでよいと判断し，かつ統合済みになった．統合済みだけでは完了にしない

## 外部の mod

| mod | upstream | rev | 扱い |
|---|---|---|---|
| `mods/paddock/` | https://github.com/choam2426/herdr-paddock の `mods/paddock/` | `7097217e69d8cfc833d0746b19f9baf2263ab076` | fork（下の変更を加えている） |
| `mods/activity/` | https://github.com/yama-lei/herdr-editor-layout の `mods/activity/` | `5220dcd` | fork（下の変更を加えている） |

どちらも Apache-2.0（各 folder の `LICENSE`）。更新は upstream の新しい rev を取り込み、diff を読んでから commit する。取り込むときは、下の変更を残す。

`paddock` に加えた変更:

- 別の agent が起動した agent でペインを持つものを、親の行の下に通常の行（`agentRow` に木の線）として並べ、自分の space の位置には出さない。hc の名前を持つ端末は、行の後半に session ではなく端末名を出す（`agents-data.js` の `nested`・`role`、`agents.js`、`main.js` の `agentRows`）。確認は `nix run nixpkgs#bun -- tests/paddock-agents.test.mjs`
- upstream の `hooks/`（Claude Code・Codex・Pi の内部の sub-agent を label で載せる hook）は取り込み、Claude Code の分を dotfiles の `claude/settings.json` に登録した。内部の sub-agent の行は spaces の一覧には出さず（`main.js` の `agentRows` から `joinSubs` を外した）、agents-tree の側だけに出す

`activity` に加えた変更:

- `tasks.js`・`tasks-data.js` を追加した（上の「Tasks の画面」）
- `files.js` の Reveal in File Manager を，macOS では `open -R` で Finder に出すようにした（元は Linux の `gdbus`・`xdg-open` だけで，macOS では何も起きなかった）
- `browse.js` を追加した。Names（repo の全ファイルをパスで絞り込む）と Contents（`search.js`）を切り替える検索バーを、ファイルツリーの上に置く。Names の結果は、一致したファイルだけのツリーで出す（子が 1 つだけのフォルダは `papers/wiss2026` のように 1 行にまとめ、フォルダを押すと閉じる）。ツリーの行を作る処理は `path-tree.js`。確認は `nix run nixpkgs#bun -- tests/path-tree.test.mjs`
- ファイルのアイコンを、upstream の `ficons/`（Material Icon Theme の色付きアイコン）から、`icons/` の単色の folder・file に替えた（`common.js` の `fileImage`）。`ficons/` は消した
- 各画面の見出しを大文字にしない。Explorer の見出しを Files にした
- editor の見出しから Open in VS Code を消した
- Markdown は Preview で開く。Preview・Side by side・Edit を切り替えるボタンを並べた（`common.js` の `segmented`）
- Markdown の Preview で、別の行の数式（`$$…$$`、`\[…\]`）を RaTeX の `ratex-svg` で SVG にして表示する（`math.js`）。`ratex-svg` は dotfiles の `homebrew.nix` が `yosukeiida/casks-personal/ratex` で入れる。文中の数式（`$…$`）は Unicode の文字に置き換えて表示する（`tex.js`。ギリシャ文字・記号・上付きと下付き・`\frac` を a/b に）。Herdr app の Markdown の表示は、文中の画像も `<sub>`・`<sup>` も描かないため。確認は `nix run nixpkgs#bun -- tests/tex.test.mjs`
- HTML のファイルは、開くと既定のブラウザでも開く。editor の pane にはソースと「Open in browser」のボタンを出す
- 端末に出たファイルのパスを Cmd-click すると、手元の端末でもリモートの端末でも Files と同じ方法で開く（`link.js`。layout の `link_handlers` で有効になる）。HTML は既定のブラウザだけで開き（リモートなら手元にコピーする。1 ファイルだけなので、相対リンク先は開けない）、ほかはクリックした端末のタブの editor の pane で開く。ディレクトリと、存在しないパスは Herdr app の既定の動作に任せる。`README.md` のようにファイル名だけの表記は、Herdr app がリンクとして扱わない。確認は `nix run nixpkgs#bun -- tests/link-path.test.mjs`
- PDF のページに付けていた Ctrl+ホイールの拡大（`on_scroll_wheel`）を、ページの外側の要素に移した（`viewer.js`）。`v_virtual_list` の renderer の中で handler を付けると例外になり、PDF のページが 1 枚も描かれなかった
- Files の定期の再読み込み（`files.js` の `REFRESH`）で、開いたフォルダの中身が 1 つ前に開いたフォルダのものにずれる不具合を直した。JS が先頭に root（`""`）を渡しているのに、shell の側でも root を足しており、root の一覧が 2 回出ていた

`activity` は Linux で作られており、macOS では次の機能が動かない: Explorer の削除（`gio trash`）、file の clipboard（`wl-clipboard`・`xclip`）。PDF の表示は `pdftoppm`、画像・動画は `ffmpeg`・`ffprobe` が要る。
