#!/usr/bin/env bash
set -uo pipefail

root=$1
shift

norm() {
  local out=() s IFS=/
  for s in $1; do
    case $s in
      "" | .) ;;
      ..)
        [ ${#out[@]} -gt 0 ] || return 1
        unset "out[${#out[@]}-1]"
        ;;
      *) out+=("$s") ;;
    esac
  done
  printf '%s' "${out[*]}"
}

# 走査を$( )の中に直接書かない: macOSの/bin/bash（3.2）は$( )の中のcaseのパターンを構文エラーにする
scan() {
  for md in "$@"; do
    [ -f "$root/$md" ] || { echo "$md: 文書が無い"; continue; }
    dir=$(dirname "$md")
    grep -on '`[^` ]*/[^` ]*`' "$root/$md" | while IFS= read -r hit; do
      line=${hit%%:*}
      tok=${hit#*:}
      tok=${tok#\`}
      tok=${tok%\`}
      tok=${tok%%:[0-9]*}
      case $tok in
        '~'* | /* | http* | *[\$\<\*\{@#]*) continue ;;
      esac
      case $tok in
        ./* | ../*) base=$dir ;;
        *) if [ -e "$root/$dir/${tok%%/*}" ]; then base=$dir; else base=.; fi ;;
      esac
      p=$(norm "$base/$tok") || continue
      # 先頭の要素がこのrepoに無いパスは失敗にしない: dotfiles-privateのパスや例の名前（../../victim）まで当たる
      [ -e "$root/${p%%/*}" ] || continue
      [ -e "$root/$p" ] || echo "$md:$line: \`$tok\`がこのrepoに無い"
    done
  done
}

missing=$(scan "$@")
if [ -n "$missing" ]; then
  printf '%s\n' "$missing" >&2
  exit 1
fi
