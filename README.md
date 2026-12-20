# agent-nix

Appleシリコン Mac と Ubuntu 24.04 LTS（x86_64）に、開発用 Agent の環境を構築します。管理者が端末共通のアプリを導入し、専用ユーザーが Nix と Home Manager で開発ツールを設定します。ログイン、VPN への参加、サービスの公開、ジョブの実行は行いません。

## 導入内容

| ツール | macOS | Ubuntu |
|---|---|---|
| [Rex](https://www.superlogical.com/rex/docs/installation) | 公式 DMG のアプリと公式 flake の CLI | [公式 flake](https://www.superlogical.com/rex/docs/linux/installation) の CLI。サーバーの自動起動は無効 |
| Claude Code、Codex CLI | Nix | Nix |
| ChatGPT | Homebrew の `chatgpt` | `--desktop` で[公式 .deb](https://learn.chatgpt.com/docs/linux/linux-app) |
| Tailscale | Homebrew の `tailscale-app` | 公式 apt リポジトリ |
| Xcode、iOS Simulator | Mac App Store、iOS ランタイム、専用ユーザーの iPhone 1 台 | macOS 専用 |
| Android Emulator | SDK 35、Google APIs、arm64-v8a | SDK 35、Google APIs、x86_64 |
| 1Password | デスクトップアプリと `op` | `op`。デスクトップアプリは `--desktop` で追加 |

`mobile` が既定です。最小限の環境だけを作る場合は管理者用のアプリ導入を省略できます。

| Agent のプロファイル | 内容 |
|---|---|
| `minimal` | Git、ripgrep、fd、jq、Home Manager |
| `frontend` | `minimal` と Node.js 24、pnpm、Rex CLI、Claude Code、Codex CLI |
| `mobile` | `frontend` と JDK 21、Android SDK・Emulator・AVD、Mac では iPhone Simulator の準備 |

## 1. 準備する

- 管理者と非管理者の `agent` を分けます。専用ユーザーのホームは Mac が `/Users/agent`、Linux が `/home/agent` です。sudo や Nix の `trusted-users` 権限を Agent に与えないでください。
- [Nix](https://nix.dev/install-nix) をマルチユーザー構成で導入し、両方のログインシェルから利用可能にします。Mac は macOS 26 以降を想定し、管理者が [Homebrew](https://brew.sh/) を `/opt/homebrew` に導入します。Xcode とエミュレーター用の十分な空き容量を確保してください。
- 各ユーザーが確認済みの同一コミットをそれぞれ取得し、リポジトリのルートで実行します。管理者が実行するコピーは Agent から書き換えられない場所に置きます。スクリプト全体を sudo で実行しないでください。

事前確認のみなら次のコマンドを実行します。インストールや Nix のビルドは始まりません。

```bash
bash setup.sh admin plan
bash setup.sh agent plan mobile
```

## 2. 管理者が共通アプリを入れる

Mac または GUI のない Ubuntu では次の 2 行を実行します。

```bash
bash setup.sh admin apply
bash setup.sh admin check
```

Ubuntu Desktop で ChatGPT と 1Password の GUI も必要な場合はこちらを使います。デスクトップ環境自体はインストールしません。

```bash
bash setup.sh admin apply --desktop
bash setup.sh admin check --desktop
```

- **Mac** では [mas](https://github.com/mas-cli/mas) を使います。初回は管理者が App Store で Xcode を「入手」してから再実行します。既存の `/Applications/Xcode.app` は再利用します。必要な場合は対話端末でライセンスを読み、初期セットアップを承認します。利用できる iOS ランタイムがなければ `xcodebuild -downloadPlatform iOS` が取得します。システム全体の `xcode-select` は変更しません。
- **Ubuntu** では sudo で apt の署名鍵とリポジトリ、必要なライブラリを追加します。署名鍵のハッシュ不一致や既存設定との競合時は停止します。パッケージによりデーモンが起動する場合があります。KVM を利用できることと `agent` の `/dev/kvm` へのアクセスを確認してください。グループの変更は行いません。

## 3. 専用ユーザーで適用する

`agent` のログインシェルで実行します。Android SDK の利用規約は対話で確認します。インストール後の検査にはハードウェアアクセラレーションの確認が含まれます。

```bash
bash setup.sh agent apply mobile
bash setup.sh agent check mobile
```

ログインシェルで Home Manager の環境変数を使うには、以下を一度読み込みます。既存のシェル設定は自動で書き換えません。

```bash
. "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
emulator -list-avds
```

- [Android SDK](https://developer.android.com/tools/sdkmanager) は `~/.local/share/agent-nix/android-sdk` に配置し、`agent_api35` を作成します。同名で異なる AVD があれば停止します。起動例は `emulator -avd agent_api35 -no-window -no-audio` です。
- Mac では利用可能な最新の iOS ランタイムに iPhone があれば再利用します。なければ対応機種を 1 台作成します。確認には `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list devices available` を使います。Simulator の起動や GUI 操作は行いません。
- 中断した場合は原因を解消し、同じコマンドを再実行します。Home Manager の切り替え後に SDK の導入が失敗しても、適用済みの CLI は残ります。

## 認証と無人運用

- Tailscale への参加、Mac の拡張機能の許可、Apple Account と各アプリの認証は管理者が個別に行います。インストールだけでは再起動後の接続や GUI の利用は保証されません。FileVault の解除経路は別途確認してください。
- 1Password の導入に個人のサインインは不要です。無人処理には別ユーザーと用途を限定した Service Account を用意し、トークンを Agent の環境変数、リポジトリ、Nix store や公開 CI に入れないでください。
- Nix の依存は `flake.lock`、Rex の DMG、Android CLI tools と Ubuntu 版 ChatGPT の初期配布物は SHA-256 で固定します。Homebrew、apt、App Store、Google の SDK パッケージは別の更新経路です。配布終了やハッシュ変更時は公式の配布元を確認して更新します。
- Nix 部分の復旧には `home-manager generations` で正常な世代を確認し、対応する世代の `activate` を専用ユーザーで実行します。共通アプリ、SDK、AVD、認証状態は巻き戻りません。

## 検証

```bash
bash tests/run.sh
nix --extra-experimental-features 'nix-command flakes' flake check --all-systems --no-build --no-update-lock-file
nix --extra-experimental-features 'nix-command flakes' flake check --no-update-lock-file
```

オフラインテストはインストーラーをモック化し、再実行、破損したファイル、同意の拒否、既存データとの競合を確認します。CI は各 OS で Home Manager の 3 構成をビルドします。実機への適用、App Store の操作、エミュレーターの起動はテストに含まれません。
