# dotfiles

Macのnix-darwin・home-manager・Homebrewの共通層と，agentの設定の本体．**public repo**．YosukeのMac2台と秘書のVMの構成は`../dotfiles-private`のflakeにあり，このrepoをflake inputとして使う．

## publicとprivateの境界

- ここには公開できるものだけを置く．公開したくない自作skill・経験知・調査記録・研究室skillのvendorは`../dotfiles-private`（private repo）にある．判断に迷ったらprivate側に置く（後からpublicへ昇格できる）
- public flakeはprivateへのアクセスなしで評価できること．privateなソースをflake inputにしない（公開CIが壊れる）．privateなものは実行時の存在チェックで任意化する
- `nix/`は他人もforkして使う層（入口は`nix/hosts/darwin/common/`）で，個人の値を入れない．Yosuke専用の層は`dotfiles-private/nix/hosts/yosuke/`
- 秘密値（agenix）の`agenix -e`・`-r`はこのrepoの`secrets/`で行う．`dotfiles-private/nix/hosts/yosuke/secrets.nix`は参照するだけ

## privateへの実行時依存

public側のコードがprivateの実体を前提にしている箇所．private側の構成を変えるときはここを確認する．変数は`dotfiles-private/nix/hosts/yosuke/common.nix`が設定する．

- `claude/hooks/experience-inject.sh`: `EXPERIENCE_DIR`（`dotfiles-private/experience`）から`~/.claude/experience-index.md`を生成する
- `claude/hooks/knowledge-recall.py`とwrap-up skill: `KNOWLEDGE_DIR`のノートを読む
- private skills: `yosuke/common.nix`のpostActivationが`dotfiles-private/agents/skills/*`を`~/.claude/skills`・`~/.codex/skills`へsymlinkする

## skillの置き場所

| 種類 | 置き場所 | 更新 |
|---|---|---|
| 自作・公開できる | `YosukeIida/personal-agent-skills`（別repo，root直下に`<skill>/SKILL.md`） | 編集即時反映 |
| 自作・公開したくない | `dotfiles-private/agents/skills/` | 編集即時反映 |
| 外部・upstreamがmarketplaceを配っている | plugin（`claude/settings.json`の`extraKnownMarketplaces`と`enabledPlugins`） | `autoUpdate`を付けたものは自動更新．diffの目視はしない |
| 外部・公開repo/gist由来（marketplaceが無い），正本が別repoにある自作（latex-devkit） | `agents/skills/<name>`（vendor） | `sync-external-skills.sh`（rev pin）→ diffを目視 → commit |
| 外部・研究室（private repo由来） | `dotfiles-private/agents/skills/tmllab-*`（vendor） | `dotfiles-private/sync-lab-skills.sh` → diffを目視 → commit |

- 環境との差（python3ガードなど）は，pluginを書き換えずに環境の側の例外で吸収する
- marketplaceはあっても，upstreamがpluginの`version`を上げない・Codex用のplugin定義が無いもの（例: writing-quotation）はvendorにする．vendorは取り込むたびに内容のdiffを目視する（プロンプトインジェクション対策）
- 新しいskillディレクトリを足したら`darwin-switch`が必要（symlinkを張るため）
- `gh skill`はpreview・search・publishだけに使い，`install`・`update`で自分の環境に配備しない．

## 落とし穴

- `~/.claude/`・`~/.codex/`の設定ファイルの多くはこのrepoへのsymlinkで，`/plugin install`などによる書き換えも`claude/settings.json`に直接入る
- `darwin-switch`は`dotfiles-private`のflakeに`--override-input dotfiles git+file://<このrepo>`を渡して適用する．このrepoのnixの変更もそこで効く
- Claude Code・Codexのアカウント切替は`tools/agent-switch/`（設計と検証記録は同README）
- Claude CodeのBashツールは`CLAUDE_CODE_SHELL=bash`でbashで動く（人の端末はzsh）．agentのコマンドから使う関数・aliasは`zsh/zshrc`に書かず`shell/common.sh`に書く．`zsh/zshenv`の非対話シェル用の処理はBashツールでは走らない
