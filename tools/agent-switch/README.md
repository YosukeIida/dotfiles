# agent-switch

Claude CodeとOpenAI Codexのマルチアカウントを，**再ログインなし**でシェルの1コマンドで切り替えるzshプラグイン．

- `cc`: Claude Codeのアカウント（`CLAUDE_CONFIG_DIR`）とsub・apiのモードを切り替える
- `cx`: Codexのアカウント（`CODEX_HOME`）とDesktop App用の認証を切り替える

> [YosukeIida/dotfiles](https://github.com/YosukeIida/dotfiles)の`tools/agent-switch/`として開発している．APIが安定したら独立repoに切り出す予定である．ただし，シムとruntimeのガードの配備は，今はdotfilesの`nix/home/files.nix`が受け持っている．

## 設計

**認証だけをアカウントごとに分け，会話履歴・skills・設定は共有する．**

- 各ツールの標準ホーム（`~/.claude`，`~/.codex`）が実体を持つ．アカウントのディレクトリ（`~/.codex-<name>`など）は，認証とアカウント固有のファイルだけを実体で持ち，他は標準ホームへのsymlinkにする．
- 切替はターミナルごとの環境変数（`CLAUDE_CONFIG_DIR`・`CODEX_HOME`）のexportだけで行う．環境変数を継承しないGUIのアプリには，標準ホームの認証ファイルのsymlinkを差し替える（`cx app <name>`）．
- プロファイルとみなすのは，マーカー`.agsw-profile`を置いたディレクトリだけである．ディレクトリの有無で判定しないのは，prefix（`~/.claude-<name>`）がagent-switchと無関係な既存のディレクトリにも合致するためである（実例: `~/.claude-science`はClaude Scienceアプリのデータ）．
- `bin/*`はbash，`lib/*`と`completions/*`はzshで書く．両方から使う判定（マーカーの規則，`account_id`の取得）は，実装が分かれないよう`bin/agsw-*`の実行可能なスクリプトに置く．

### ClaudeとCodexの非対称（重要）

Claude CodeのOAuthのトークンは，ファイルではなく**macOSのKeychainに`CLAUDE_CONFIG_DIR`ごとのエントリ**で保存される．このため，次のようになる．

- `cc <name>`のシェルの切替は，本物の認証の分離になる（アカウントのディレクトリごとに一度`/login`が必要）．
- `cx app`と同じsymlinkの差し替えでは`cc app`を作れない（下記「`cc app`の検証」）．Desktop AppとVS Codeの拡張は，`CLAUDE_CONFIG_DIR`を無視し，常に`CLAUDE_CONFIG_DIR`が未設定のアカウントで動く．
- 既定のアカウント（既定名`labteam`，`AGSW_CLAUDE_DEFAULT_NAME`で変更可）は`unset CLAUDE_CONFIG_DIR`に当たる．`export CLAUDE_CONFIG_DIR=~/.claude`にすると，Keychainのエントリが既定と別になるので，必ずunsetを使う（`cc`が受け持つ）．

## インストール

```bash
git clone --depth 1 --filter=blob:none --sparse https://github.com/YosukeIida/dotfiles ~/.agent-switch
git -C ~/.agent-switch sparse-checkout set tools/agent-switch
echo 'source ~/.agent-switch/tools/agent-switch/agent-switch.plugin.zsh' >> ~/.zshrc
```

プラグインはsourceの時に関数を定義するだけで，ファイルを書き換えない．対話シェルでは，Codex App用の`auth.json`（共有symlink）が実ファイルかリンク切れのときだけ警告を出す．修復は`cx`の実行時にだけ行う（下記「Codexの認証ファイルの保護」）．

既定のアカウントを固定するときは，自分のzshenv・zshrcに，**ディレクトリの有無ではなくマーカー**でガードして書く．`-d`だけでは，prefixに偶然合致した未管理のディレクトリでもCodexが直接使えてしまい，`cx`のガードと食い違う．

```zsh
# 例: 新しいシェルは常に work アカウントで開始
[[ -f "$HOME/.codex-work/.agsw-profile" ]] && export CODEX_HOME="${CODEX_HOME:-$HOME/.codex-work}"
```

### 設定変数（sourceの前に定義する．すべて任意）

| 変数 | 既定値 | 用途 |
|---|---|---|
| `AGSW_CLAUDE_HOME_PREFIX` | `$HOME/.claude-` | Claudeのアカウントのディレクトリの接頭辞 |
| `AGSW_CODEX_HOME_PREFIX` | `$HOME/.codex-` | Codexのアカウントのディレクトリの接頭辞 |
| `AGSW_CODEX_APP_AUTH` | `$HOME/.codex/auth.json` | Codex Appが見る認証のsymlinkの場所 |
| `AGSW_CLAUDE_ASSETS_DIR` | （なし） | setup-claude-accountが`settings.*.json`などを直接リンクする元 |
| `AGSW_CLAUDE_DEFAULT_NAME` | `labteam` | `cc`が「`CLAUDE_CONFIG_DIR`が未設定」として扱うアカウント名 |
| `AGSW_ALLOW_RAW_LOGIN` | （未設定） | `1`にすると，`codex login`・`logout`の共有symlinkのガードを無効にする |

## セットアップ（アカウントのディレクトリの作成）

### Codex

```bash
# 初回: 既存 ~/.codex の auth.json だけを分離（sessions等は動かさない・即時完了）
./bin/setup-codex-account migrate work

# 2アカウント目
./bin/setup-codex-account personal
CODEX_HOME="$HOME/.codex-personal" codex login
```

### Claude Code

既定のアカウント（labteam）は`~/.claude`をそのまま使うので，セットアップは不要である．2つ目以降は次のとおり．

```bash
./bin/setup-claude-account personal
CLAUDE_CONFIG_DIR="$HOME/.claude-personal" claude   # 起動後 /login
```

### 既存のディレクトリの取り込み（`--claim`）

setupスクリプトは，マーカーが無く空でない既存のディレクトリを，中身を一覧したうえで拒否する．`cc`・`cx`の側だけで拒否しても，マーカーを付ければ通る迂回路が残り，無関係なアプリのデータを取り込んでしまうためである．agent-switchのプロファイルだと確かめたディレクトリだけを，`--claim`を付けて取り込む．`.agsw-profile`の導入前に作ったプロファイルも同じ手順でマーカーが付く．setupスクリプトはsymlinkを張り直すだけなので，既存の認証と状態には触らない．

```bash
./bin/setup-claude-account personal --claim
./bin/setup-codex-account labteam --claim
./bin/setup-codex-account personal --claim
```

`--claim`は未管理のディレクトリを取り込むフラグで，実ファイルになった`auth.json`を取り込む`setup-codex-account adopt <name>`とは別のものである．

### setupスクリプトの検査

- プロファイル名は`bin/agsw-check-name`が検査する（パスの脱出と予約語）．Claudeでは`AGSW_CLAUDE_DEFAULT_NAME`の名前も予約語になる．`cc labteam`は`CLAUDE_CONFIG_DIR`の未設定を意味するので，`~/.claude-labteam`を作っても使われない．
- 共有symlinkを張る先に実ファイル・実ディレクトリがあれば，何も変えずに中断する．`ln -sfn`は，実ファイルを置き換えて内容を失わせ，実ディレクトリの中には同名のリンクを作って半壊させるためである（2026-07-28実測）．
- マーカーは正規化が終わってから作る．先に作ると，途中で失敗した半端なディレクトリが管理下と誤認される．

## 日常の使い方

```bash
cx                # 状態表示（shell / App の email + plan + account_id / 起動中デーモン）
cx list           # プロファイル一覧（email + plan 付き。* = このシェル、@ = Codex App）
cx work           # このターミナルを work に切替
cx app personal   # Codex App 用の認証を personal に切替（App再起動で反映）

cc                # 状態表示
cc list           # プロファイル一覧（* = このシェル）
cc personal       # このターミナルを personal に切替
cc labteam        # デフォルトに戻す（= unset。App/拡張と同じ認証）
cc api            # このターミナルを API key モードに切替（新しいターミナルは sub）
cc personal sub   # このターミナルを personal + subscription モードに
```

> **`cc app`は無い．** `cc app <name>`はエラーになる（理由は下記「`cc app`の検証」）．黙って`cc <name>`として扱うと，Appも切り替わったと誤解させる（2026-07-28に起きた）．Desktop AppとVS Codeの拡張は，シェルで何に切り替えても，常に非ハッシュの`Claude Code-credentials`（`CLAUDE_CONFIG_DIR`が未設定のアカウント）を読む．

### 引数の解釈（`cc`と`cx`で共通）

どちらも**1語目がサブコマンド**の位置で固定して解釈する．余分な引数は黙って捨てずにエラーにする．

| 形 | `cc` | `cx` |
|---|---|---|
| 引数なし | 状態表示 | 状態表示 |
| `list` | プロファイル一覧 | プロファイル一覧 |
| `<name>` | アカウント切替 | アカウント切替 |
| `app <name>` | **未実装（エラー）** | App用認証の切替 |
| `api`・`sub` | モード切替（`cc`のみ） | — |
| `<name> api`・`<name> sub` | アカウント＋モード | — |

**アカウント（`personal`・`labteam`など）はサブスクリプションの軸，`api`・`sub`はモードの軸**である．APIキーは1つしかないので，モードはアカウントの次元ではない．よって`cc api <name>`は受け付けない（`cc <name> api`の順で指定する）．

モードは`AGSW_CLAUDE_MODE`のexportで，アカウントと同じくそのシェルだけに効く．apiのとき，claudeのシム（`shims/claude`）が起動時に`$CLAUDE_CONFIG_DIR/api-mode-overlay.json`を`--settings`で重ねる．ファイルを書き換えないので，他の端末と起動済みのセッションは影響を受けない．新しい端末の既定をapiにするなら，`~/.zshenv`に`export AGSW_CLAUDE_MODE=api`を書く．

`cc`・`cx`はタブ補完に対応する（`completions/`）．

### Codexのapp-serverのcontrol socketはCODEX_HOMEごとに分かれる

`codex doctor --json`で確かめられるとおり，managed daemonのcontrol socketとstate dir（`$CODEX_HOME/app-server-control/`，`$CODEX_HOME/app-server-daemon/`）は`$CODEX_HOME`ごとに別である．他のツールが起動した無関係な`codex app-server`のプロセス（agmsgが別のprojectのために起動したもの，Codex Desktop App自身のプロセスなど）が動いていても，今のシェルのアカウントの切替には影響しない（2026-07-09実測: `cx`で切り替えて`codex`のTUIを起動し，`/status`のアカウントが毎回一致した）．

そのため，`cx`は自分の`$CODEX_HOME`に紐づくmanaged daemonのpid fileだけを見る．`pgrep -f 'codex app-server'`で全プロセスを走査して`CODEX_HOME`の違いを警告する方式は，無関係なプロセスまで拾う誤検知だったので採らない．

## Codexの認証ファイルの保護

`CODEX_HOME`が未設定のまま素の`codex login`を実行すると，共有symlink（`~/.codex/auth.json`）が別アカウントの**実ファイル**で上書きされる（2026-07-11に発生）．放置すると別アカウントの認証が残り，`cx app`の切替も拒否される．次の仕組みで検知・修復・予防する．`auth.json`の3状態（正常なsymlink，実ファイル，不在かリンク切れ）と修復の条件は，`bin/codex-auth-doctor`の冒頭にある．

- 修復: `cx`（状態の表示）が毎回`bin/codex-auth-doctor --fix`を実行する．実ファイルの`account_id`が既存のプロファイルのただ1つと一致すれば，同じアカウントの新しいトークンとみなしてそのプロファイルへ移し，symlinkを戻す．それ以外は案内だけを出す．
- 予防: `codex()`のラッパーが，書き込み先が共有symlinkになる`codex login`・`codex logout`を警告し，対話なら続行を確かめ，非対話なら拒否する．正しい手順は，`cx <name>`でアカウントを選んでから`codex login`を実行することである．
- 通知: launchd（`WatchPaths`）が`~/.codex/auth.json`の変更のたびに`bin/codex-auth-watch`を起動し，実ファイルになっていればmacOSの通知を出す（修復はしない）．定義は`dotfiles-private/nix/hosts/yosuke/common.nix`の`launchd.user.agents."codex-auth-watch"`にある．
- 取り込み: doctorが自動で修復しない未知のアカウントは，`./bin/setup-codex-account adopt <name>`でプロファイルへ取り込む．取り込み先に`auth.json`があれば，`account_id`が一致するときだけ上書きする．

### runtimeのガードのPATHへの注入

基本の環境にはnode・pythonを置かない．agentの中では，`runtime-guards/`のガードが`node`・`npm`・`npx`・`python`・`python3`の名前でPATHの先頭に入り，pluginの処理だけを通す．各ガードが通す条件は，`runtime-guards/node-guard.sh`と`runtime-guards/python-guard.sh`の冒頭にある．

| agent | 注入するディレクトリ | 中身 |
|---|---|---|
| Claude Code | `~/.local/share/claude-runtime/fallback` | `node`・`npm`・`npx` → `node-guard.sh`，`python`・`python3` → `python-guard.sh` |
| Codex | `~/.local/share/codex-runtime/bin` | `node`・`npm`・`npx` → `node-guard.sh` |

注入は実行可能なシム（`shims/claude`・`shims/codex`，配備先は`~/.local/share/agent-switch/shims`）が行う．`zsh/zshenv`と`zsh/zshrc`がシムのディレクトリをHomebrewより前に置くので，`claude`・`codex`は必ずシムを通って起動する．`lib/claude.zsh`・`lib/codex.zsh`のzshの関数も同じ注入を行う（二重に走っても重複しない）．シムを通らない起動（GUIのCodex Appなど）には効かない．

### シム方式にした理由（Claude Codeのpluginのhook）

**zshの関数では不十分だった理由（2026-07-28実測）**

`openai-codex`プラグインのSessionEndのhookが

```
SessionEnd hook [node "${CLAUDE_PLUGIN_ROOT}/scripts/session-lifecycle-hook.mjs" SessionEnd] failed: /bin/sh: node: command not found
```

で落ちる事象を調べた結果は，次のとおりである．

- hookは`/bin/sh -c`で起動されるが，**claudeのプロセスのenv（PATHを含む）をそのまま継承する**．sandboxの設定，SessionEndのタイミング，PATHのサニタイズはどれも関係しない（runtimeをPATHに入れて`claude -p`を走らせると，SessionStart・Stop・SessionEndのすべてで`node`が解決できた）．
- したがって原因は，claudeのプロセスのPATHにnodeが無いことだけである．PATHから`claude-runtime`を外して`claude -p`を走らせると，上のエラーが一字一句再現する．
- 旧実装の注入は`lib/claude.zsh`の`claude()`**zshの関数**にしか無かったので，非対話シェル（`zsh -c`・bash・sh）からの起動，herdr・cmuxが自プロセスのenvのままspawnしたclaude，関数が定義される前に起動していた古いシェルでは注入されない．実際，`herdr server`のPATHには`claude-runtime`が入っていない（実測）ので，herdrが直接spawnしたclaudeはこの状態になる．

シムは実行可能なファイルなので，シェルの種類によらず，PATHを継承した子プロセス（`herdr server` → claudeなど）にも効く．`settings.json`の`env`でPATHを渡す方法は**採らない**．`env.PATH`はPATHを丸ごと置き換え，`${PATH}`も展開されないためである（実測で`/bin/sh: sh: command not found`になった．devshellのPATHも壊れる）．

`claude()`のzshの関数は，シムがまだ配備されていない古いシェルのために残している．シムの注入は冪等なので，二重に走ってもPATHは汚れない．

#### 効く範囲と効かない範囲（重要）

シムが効くのは，**PATHを継承して`claude`を起動するプロセス**に限る．

| 起動経路 | シムを通るか |
|---|---|
| 対話シェル（`zsh -ic`・`zsh -lic`）| ✅ |
| 非対話シェル（`zsh -c`・`zsh -lc`・bash・sh）| ✅ |
| PATHを継承した子プロセス（herdr・cmux → claude）| ✅ |
| **launchdが起動するGUI（Claude Desktop・VS Codeの拡張）** | ❌ **効かない** |

launchdはzshの起動ファイルを読まないので，GUIのプロセスのPATHにシムのディレクトリが入らない．GUIがspawnした`claude`はシムを通らず，pluginのhookは従来どおり`node: command not found`になりうる．**これは旧実装（zshの関数）でも同じで，シム方式が悪化させたわけではないが，解決もしていない．** GUIの経路まで直すにはlaunchdの環境変数（`launchctl setenv`や`launchd.user.agents`の`EnvironmentVariables`）に頼る必要があり，未着手である．

PATHの順序にも注意が必要である．`~/.zprofile`の`brew shellenv`が`/opt/homebrew/bin`をPATHの先頭へ押し込むので，`zsh/zshenv`で並べるだけではログインシェルで崩れる（2026-07-28実測: シムも`~/.agents/bin/codex`もHomebrewに負けていた）．そのため，`zsh/zshenv`で`dot_path_priority`を定義し，`zsh/zprofile`（`brew shellenv`の後）と`zsh/zshrc`から呼び直している．

## `cc app`の検証

`cc app`（Desktop App・VS Codeの拡張のアカウントの切替）は未実装である．設計の方針と，着手前に測ることを記録する．

**要件**: GUIとCLIが**同じアカウントを同時に**使えること（Codexでは`cx app`で成り立っている）．

**Codexが満たしている不変条件**: `~/.codex/auth.json`がsymlinkなので，そのアカウントのトークンの実体は1つしかない．refreshはsymlinkを貫通して実体にin-placeで書き込まれるので，GUIとCLIのどちらがrefreshしてもずれない．

**Claudeで同じ不変条件を作る方法**: Keychainのエントリはsymlinkできないので，**コピーではなくmove**でしか作れない．

- 共有スロット = 非ハッシュの`Claude Code-credentials`（GUI・拡張が読む唯一の場所．`CLAUDE_CONFIG_DIR`が未設定のCLIも同じエントリを読む ＝ **同時に使える**）
- パーク中のアカウント = `Claude Code-credentials-<SHA256(dir)[0:8]>`
- `cc app <name>`は，今のスロットの占有者をパークし（move out），`<name>`をマウントする（move in）．移動元を消すことで，各アカウントのトークンが常に1か所にしか無い状態を保つ
- 共有スロットに載っているアカウントは，`cc <name>`でも`unset CLAUDE_CONFIG_DIR`になる（ポインタのファイルから導く）

**着手前に測ること**:

1. **Keychainと`.credentials.json`の相互削除**（最重要）．Claude Codeのcredential storeは「Keychainを優先し，`~/.claude/.credentials.json`へフォールバックする」組み合わせで，片方への書き込みが成功すると他方を削除するクリーンアップを持つ（[claude-code#37512](https://github.com/anthropics/claude-code/issues/37512)の解析）．実際に`~/.claude/.credentials.json`が存在する．**Keychainのエントリが勝手に消える事象が観測されたら，実装は見送る**（土台が不安定なままmove方式を積んでも，間欠的な故障になる）．
2. **refreshTokenのローテーション**．`refreshTokenExpiresAt`のフィールドがあり，[#68241](https://github.com/anthropics/claude-code/issues/68241)は「single-use refresh tokenが既に消費された」と書いている．ローテーションするならmove方式が必須である（コピーでは必ず壊れる）．

**却下した代替案**: `CLAUDE_CODE_OAUTH_TOKEN`（`claude setup-token`の長寿命トークンを環境変数で渡す）．config dirが1つで済み，symlinkも不要という利点がある．しかし，[#37512](https://github.com/anthropics/claude-code/issues/37512)（環境変数を設定すると，終了時にKeychainのエントリを**削除する**），[#68241](https://github.com/anthropics/claude-code/issues/68241)（古い`.credentials.json`が環境変数を隠す），[#78181](https://github.com/anthropics/claude-code/issues/78181)（長時間のプロセスで401）により使えない．GUIの切替も解決しない（環境変数はlaunchdに届かない）．

**却下した代替案2**: 全アカウントを`CLAUDE_CONFIG_DIR`にする素朴な対称化．unsetのスロットを誰も占めなくなり，GUI・拡張のアカウントが宙に浮くので，`cc app`とセットでなければ今より悪くなる．

## 動作要件

- zsh（bash・fishは未対応．独立repoにするときにeval-init方式への移行を検討する）
- デーモンの警告はmacOSが前提
- アカウントの表示（Claudeのemail・org，Codexのemail・plan・account_id）は`jq`を使う．無い環境ではその旨を表示して省く

## 検証記録（2026-07-02実測）

設計の根拠とした実測．将来の版で挙動が変わったら，ここを更新する．

1. **ClaudeのKeychainはディレクトリ単位で分かれる**: 認証情報を持たないテスト用の`CLAUDE_CONFIG_DIR`で`claude -p`を実行すると`Not logged in`になる（既定のKeychainのエントリは流用されない）．Keychainには`Claude Code-credentials`（既定用）のエントリがある．
2. **Claudeのidentityのファイルの場所**: `CLAUDE_CONFIG_DIR`が未設定のときは`~/.claude.json`（ホームの直下）が実体である（mtimeで実測）．`~/.claude/.claude.json`は更新されない古い場所である．設定時は`$CLAUDE_CONFIG_DIR/.claude.json`．
3. **Codexの`auth.json`の書き込み**: `codex-rs/login/src/auth/storage.rs`の`FileAuthStorage::save()`は，truncateしてin-placeで書き込み，symlinkをたどる．したがって，symlinkで共有してもトークンのrefreshで壊れない．`config.toml`の書き込みは`resolve_symlink_write_paths`でsymlinkを解決してからatomic writeする（symlinkは壊れない）．
