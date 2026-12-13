---
name: latex-devkit
description: latex-devkit を使って LaTeX を Docker でビルドする操作スキル．「PDFをビルドして」「latexでコンパイルして」「ビルドして」などの表現がトリガー．外部リポジトリの papers/ 以下のプロジェクトのビルドにも対応．※既存 LaTeX プロジェクトのビルド専用．サーベイ論文の執筆工程一式（文献収集〜章ドラフト〜PDF 化）は tmllab-academic-survey-paper が担当．
allowed-tools: Bash(make:*), Bash(docker:*)
metadata:
    vendor-repo: TMLlaboratory/latex-devkit
    vendor-path: skills/latex-devkit/SKILL.md
    vendor-commit: a749683fd4f9fef7dffda772221463321849b720
---

# latex-devkit操作スキル

## 前提

[latex-devkit](https://github.com/TMLlaboratory/latex-devkit)をローカルにcloneしてあることを想定する．
clone先のパスを`$LATEX_DEVKIT_DIR`として参照する（例: `~/workspace/github.com/TMLlaboratory/latex-devkit`）．

## コア操作

`build-local`は`docker compose run --rm`でコンテナを都度起動・削除するので，`make up`は不要である．

### 内部プロジェクト（latex-devkit/projects/配下）

```bash
cd "$LATEX_DEVKIT_DIR"
make build-local PROJ=<プロジェクト名> MAIN=main.tex
```

### 外部リポジトリのプロジェクト

論文ファイルが別リポジトリの`papers/`以下にある場合，`LATEX_PROJECTS_DIR`にそのパスを渡す．

```bash
export PAPERS=/path/to/your/repo/papers

cd "$LATEX_DEVKIT_DIR"
make build-local PROJ=<プロジェクト名> MAIN=main.tex LATEX_PROJECTS_DIR=$PAPERS
```

PDFは`$PAPERS/<プロジェクト名>/output/`に生成される（`output`はlatex-devkitの既定値．プロジェクトの`latexmkrc`が`$out_dir`を書いていればそちらが優先される）．

### 別プロジェクトを追加するとき

`papers/`以下に，`latexmkrc`を置いたディレクトリを作る（例は次節）．

---

## latexmkrcについて

**原則として`latexmkrc`は変更しない．**

ビルドエラーが発生しても，まず他の原因（パッケージ不足・ファイルパス・エンコーディング等）を調査する．
`latexmkrc`の変更が必要と判断した場合は，**変更内容と理由をユーザーに確認してから**行う．

典型的な日本語LaTeXプロジェクトの`latexmkrc`例：

```perl
$ENV{'TZ'} = 'Asia/Tokyo';
$latex     = 'platex';
$bibtex    = 'pbibtex';
$dvipdf    = 'dvipdfmx %O -o %D %S';
$makeindex = 'mendex %O -o %D %S';
$pdf_mode  = 3;
# $out_dir は latex-devkit の既定値 'output' が入る。変えたいときだけ書く。
```

---

## よくあるエラーと対処

| エラー | 原因 | 対処 |
|---|---|---|
| `project not found: .../projects/<PROJ>` | `LATEX_PROJECTS_DIR`が未指定または間違い | `LATEX_PROJECTS_DIR=$PAPERS`を渡す |
| `requested image's platform (linux/amd64) does not match the detected host platform` | 既定のイメージ（`texlive/texlive:TL2024-historic`）はamd64版だけで，Apple Silicon（arm64）ではこの警告が出る | 警告のみ．pull・runが失敗したときは，READMEの「Apple Silicon」の注記に従い`DOCKER_DEFAULT_PLATFORM=linux/amd64`を付けて流し直す |
| `Overfull \hbox` | 行幅オーバー | 警告のみ．PDFは生成される |
