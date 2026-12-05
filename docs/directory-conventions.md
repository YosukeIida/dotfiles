# ディレクトリ規約（2026-07-06の監査で策定）

方針: **「コードはworkspace，書類はDocuments，Downloadsは一時置き場」**

## 理想構成

```
~/
├── workspace/
│   ├── github.com/<owner>/<repo>/   # 唯一のコード置き場（ghq 型）
│   │                                # owner は remote origin の実所有者に一致させる
│   └── overleaf/<project>/          # 非 GitHub の明示的ルートはこれのみ許可（git 管理推奨）
├── Documents/
│   ├── scans/
│   │   ├── receipts/<year>/         # 領収書（旧 ScanSnap Receipts）
│   │   ├── certificates/            # 証明書類（旧 ScanSnap Docs）
│   │   └── misc/                    # その他スキャン（旧 ScanSnap Home folder）
│   ├── tax/<year>/                  # 源泉徴収票・扶養控除申告書等
│   └── archives/                    # slack_data 等の過去エクスポート
├── Downloads/                       # 一時置き場のみ
└── texmf/                           # TeX 標準位置（現状維持）
```

## ルール

1. **Downloadsは30日で空にする**．恒久的に保存するものは，種別に応じてworkspace・Documentsへ移す．
2. **Downloadsに機密ファイルを置かない**（秘密鍵，サービスアカウントのJSON，パスワードのファイル，DBのダンプ）．鍵・トークンはagenix（`secrets/*.age`）かKeychain，パスワードはパスワードマネージャへ置く．
3. **コード・ノートブックは必ずworkspaceの下に置く**．Downloads・Documentsに.py・.ipynbを恒久的に保存しない．
4. **forkしたrepoのownerディレクトリ**は，fork元を追うだけならfork元のowner，自分でpushするならforkして自分のownerにする．
5. **同じrepoの複数のcheckoutは`git worktree`を使う**か，ディレクトリ名にブランチ由来の接尾辞を付けて意図を示す（例: s-code-etsuzan）．
6. **新しいrepoを作ったら**，最初のcommitを早く行い（unbornの状態で作業を溜めない），remoteが無いものはprivate repoを作ってpushしておく．
