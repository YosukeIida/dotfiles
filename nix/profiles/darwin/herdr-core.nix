# herdr-core を常駐させる機体（Yosuke の各 Mac と秘書の VM）で共通の定義。
# 本体は公式の install.sh が ~/.local/share/herdr-core/active/Herdr Core.app に置き、
# ~/.local/bin の herdr-core と hc から張る。更新は Herdr app が core に実行させる `hc update`
# に任せる（端末は残る）。brew の formula で入れないのは、core が /Cellar/ を含むパスでは
# `hc update` を断って brew に任せ、darwin-switch では brew の upgrade が走らないため。
{
  username,
  homedir,
}:

let
  path = "${homedir}/.local/share/agent-switch/shims:${homedir}/.local/bin:${homedir}/.nix-profile/bin:/etc/profiles/per-user/${username}/bin:/run/current-system/sw/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin";
in
{
  # 初回の導入だけを行う。入っている機体で install.sh を流すと、動いている core を
  # `server restart` で起動し直すので、更新には使わない。
  system.activationScripts.postActivation.text = ''
    if [ ! -e "${homedir}/.local/bin/herdr-core" ]; then
      su - ${username} -c 'f=$(mktemp) && curl -fsSL https://releases.herdr.dev/core/install.sh -o "$f" && sh "$f"; r=$?; rm -f "$f"; exit $r' \
        || echo >&2 "warning: herdr-core の導入に失敗した"
    fi
  '';

  # herdr-core のサーバを Aqua のセッションで起こす。SSH の connect にサーバを起こさせると、
  # その端末では login キーチェーンが使えない（接続される側の zsh/zshenv が、connect の前に launchd に起こさせて防ぐ）。
  # core は更新のたびに自分で起動し直し、元のプロセスは 0 で終わるので、KeepAlive は
  # 異常終了のときだけにする（true だと、既に動いているサーバを見て 0 で終わる起動を繰り返す）。
  launchd.user.agents.herdrCore = {
    serviceConfig = {
      Label = "com.yosuke.herdr-core";
      ProgramArguments = [
        "${homedir}/.local/bin/herdr-core"
        "serve"
      ];
      RunAtLoad = true;
      KeepAlive = {
        SuccessfulExit = false;
      };
      EnvironmentVariables = {
        # launchd は login shell を経ないので、LANG と PATH を渡す。
        LANG = "en_US.UTF-8";
        PATH = path;
      };
      StandardOutPath = "${homedir}/Library/Logs/herdr-core.log";
      StandardErrorPath = "${homedir}/Library/Logs/herdr-core.log";
    };
  };
}
