# agent-nix

Appleシリコン Mac と Ubuntu 24.04 LTS（x86_64）に、開発用 Agent の環境を構築します。管理者が端末共通のアプリと Nix を導入し、専用ユーザーが Nix と Home Manager で開発ツールを設定します。ログイン、VPN への参加、サービスの公開、ジョブの実行は行いません。

## 導入内容

| ツール | macOS | Ubuntu |
|---|---|---|
| [Rex](https://www.superlogical.com/rex/docs/installation) | 公式 DMG のアプリと公式 flake の CLI | [公式 flake](https://www.superlogical.com/rex/docs/linux/installation) の CLI。サーバーの自動起動は無効 |
| Claude Code、Codex CLI | Nix | Nix |
| ChatGPT デスクトップ | Homebrew の `chatgpt` | デスクトップ環境を検出したら[公式 .deb](https://learn.chatgpt.com/docs/linux/linux-app) |
| Claude デスクトップ、Google Chrome、OrbStack | Homebrew の Cask | 追加しない |
| Tailscale | Homebrew の `tailscale-app` | 公式 apt リポジトリ |
| Xcode、iOS Simulator、SwiftLint | Mac App Store、iOS ランタイム、専用ユーザーの iPhone 1 台、Homebrew | 追加しない |
| Android Emulator | API 35、Google APIs、arm64-v8a | API 35、Google APIs、x86_64 |
| 1Password | デスクトップアプリと `op` | `op`。デスクトップアプリは `--desktop-with-1password` で追加 |

`mobile` が既定です。マルチユーザー構成の Nix を導入済みで `minimal` だけを使う場合は、管理者用のアプリ導入を省略できます。

| Agent のプロファイル | 内容 |
|---|---|
| `minimal` | Git、ripgrep、fd、jq、Home Manager |
| `frontend` | `minimal` に下表の共通開発ツールを追加 |
| `mobile` | `frontend` に Flutter、Dart、Maestro、JDK 21、Android SDK・Emulator・AVD を追加。Mac には Ruby、Bundler、CocoaPods と iPhone Simulator を用意 |

### 共通開発ツール

| 用途 | ツール |
|---|---|
| 開発と検査 | GitHub CLI、ghq、yq、tmux、tree、unzip、actionlint、ShellCheck、Gitleaks。curl は Mac 標準または Ubuntu の apt |
| Agent・Web | Rex CLI、Claude Code、Codex CLI、Node.js 24、pnpm、agent-browser、Playwright とテスト用ブラウザ |
| 言語 | mise、Python 3.12、uv、Go |
| クラウド | AWS CLI v2、AWS CDK CLI、Google Cloud CLI、k9s、OpenTofu、Terraform |

Home Manager は `home.nix` の設定から `~/.config/mise/config.toml` を生成します。mise は Terraform 1.17.3、OpenTofu 1.13.2、`mobile` では Flutter 3.47.8 stable と同梱の Dart を専用ユーザーに導入します。これらの実体は Nix store の外に置きます。他の共通 CLI は原則として `flake.lock` の Nix パッケージで固定します。

## 1. 準備する

- 管理者と非管理者の `agent` を分けます。専用ユーザーのホームは Mac が `/Users/agent`、Linux が `/home/agent` です。sudo や Nix の `trusted-users` 権限を Agent に与えないでください。
- Mac は macOS 26 以降、Ubuntu は systemd を使用する環境を想定しています。Nix、Xcode、Flutter、ブラウザ、エミュレーター用の空き容量を確保してください。
- 専用ユーザーに既存の mise 設定がある場合は内容を確認してください。Home Manager と競合したファイルは自動で上書きしません。
- 各ユーザーが確認済みの同一コミットをそれぞれ取得し、リポジトリのルートで実行します。管理者が実行するコピーは Agent から書き換えられない場所に置きます。スクリプト全体を sudo で実行しないでください。

事前確認のみなら次のコマンドを実行します。インストールや Nix のビルドは始まりません。

```bash
bash setup.sh admin plan
bash setup.sh agent plan mobile
```

## 2. 管理者が共通アプリと Nix を入れる

両 OS とも管理者の対話端末で実行します。

```bash
bash setup.sh admin apply
bash setup.sh admin check
```

Mac では `admin apply` の最初に、電源接続中の本体の自動スリープを無効にします（`pmset -c sleep 0`）。画面の消灯時間とバッテリー駆動時の設定は変えません。

macOS 26.5 以降の[対応機種](https://support.apple.com/ja-jp/125517)では、電源接続時の起動を「常に」に設定します（`pmset -c autorestartatconnect 1`）。非対応の Mac mini（2023）でも `pmset -g cap` にこの項目が出るため、[Mac mini](https://support.apple.com/ja-jp/102852)、[Mac Studio](https://support.apple.com/ja-jp/102231)、[iMac](https://support.apple.com/ja-jp/108054) の機種 ID も照合します。対応を確認できなければ起動設定を変えずに続行します。停電復旧時の再起動（`autorestart`）の設定は維持します。

`admin check` で設定を検証できます。電源設定だけを確認するには `pmset -g custom` の AC Power 欄を見てください。

両 OS とも `admin apply` の最後に、Nix が未導入なら [Nix 公式インストーラー](https://nix.dev/manual/nix/stable/installation/installing-binary.html#multi-user-installation)の SHA-256 を検証し、`--daemon --no-channel-add` でマルチユーザー構成を導入します。ビルド用ユーザー、デーモン、共通のシェル設定、Mac では Nix Store 用の APFS ボリュームも作成されます。変更内容を確認して承認してください。

既存の Nix は再利用します。`admin apply` と `admin check` はデーモンへの接続を確認します。接続できない場合や、`/nix` などが残っているのに Nix コマンドが見つからない場合は、既存環境を上書きせず停止します。`admin check` はインストールを行いません。

Ubuntu では X11 または Wayland のセッション定義からデスクトップの有無を判定します。SSH からも同じ判定を行います。明示する場合は `plan`、`apply`、`check` に同じオプションを付けてください。デスクトップ環境自体は導入しません。

| Ubuntu のオプション | 追加する GUI |
|---|---|
| 指定なし | デスクトップ環境なら ChatGPT |
| `--headless` | なし |
| `--desktop` | ChatGPT |
| `--desktop-with-1password` | ChatGPT と 1Password |

- **Mac の準備**では Command Line Tools が必要な場合に Apple のインストール画面を開きます。完了後に `admin apply` を再実行してください。Git の取得に先に必要な場合は `xcode-select --install` で開始できます。`/opt/homebrew` がなければ [Homebrew](https://brew.sh/) の公式インストーラーの SHA-256 を検証してから起動します。
- **Mac の Xcode** は [mas](https://github.com/mas-cli/mas) で取得します。初回は管理者が App Store で Xcode を「入手」してから再実行します。既存の `/Applications/Xcode.app` は再利用します。必要な場合は対話端末でライセンスを読み、初期セットアップを承認します。利用できる iOS ランタイムが見つからない場合は、`xcrun simctl runtime scan-and-mount` で既存のイメージを探してマウントし、一覧を再確認します。それでも見つからない場合に限り `xcodebuild -downloadPlatform iOS` で取得します。その後 SwiftLint を導入します。システム全体の `xcode-select` は変更しません。
- **Ubuntu** では sudo で apt の署名鍵とリポジトリ、必要なライブラリを追加します。署名鍵のハッシュ不一致や既存設定との競合時は停止します。パッケージによりデーモンが起動する場合があります。KVM を利用できることと `agent` の `/dev/kvm` へのアクセスを確認してください。`agent` の所属グループは変更しません。

## 3. 専用ユーザーで適用する

Nix の導入後に `agent` のログインシェルを開き、以下を実行します。`agent` での Nix の再インストールや sudo は不要です。Android SDK の利用規約は対話で確認します。インストール後の検査にはハードウェアアクセラレーションの確認が含まれます。

```bash
bash setup.sh agent apply mobile
bash setup.sh agent check mobile
```

新しいシェルや Agent の起動スクリプトで次の環境設定を読み込みます。mise の shims、Android SDK、Mac の Homebrew へのパスが有効になります。既存のシェル設定は自動で書き換えません。

```bash
. "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
mise ls
playwright --version
flutter doctor
emulator -list-avds
```

- [Android SDK](https://developer.android.com/tools/sdkmanager) は `~/.local/share/agent-nix/android-sdk` に配置します。CLI Tools、adb、Platform 35、Build-Tools 35.0.0、Emulator と Google APIs のイメージを用意し、`agent_api35` を作成します。同名で異なる AVD があれば停止します。起動例は `emulator -avd agent_api35 -no-window -no-audio` です。
- Ubuntu の agent-browser は Playwright に付属する Chromium を利用します。Mac では Google Chrome を利用できます。Nix 版 Playwright のブラウザは読み取り専用です。動作確認には `playwright screenshot about:blank /tmp/blank.png` を使います。プロジェクトが別の Playwright を指定する場合は、そのディレクトリで `pnpm exec playwright install chromium` を実行してください。
- 言語のバージョンを案件で切り替える場合は、設定を確認してから `mise install` と `mise exec -- <コマンド>` を使います。
- Mac では利用可能な最新の iOS ランタイムに iPhone があれば再利用します。なければ対応機種を 1 台作成します。確認には `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list devices available` を使います。Simulator の起動や GUI 操作は行いません。
- 中断した場合は原因を解消し、同じコマンドを再実行します。Home Manager の切り替え後に SDK の導入が失敗しても、適用済みの CLI は残ります。

## 認証と無人運用

- Tailscale への参加、Mac の拡張機能の許可、Apple Account と各アプリの認証は管理者が個別に行います。インストールだけでは再起動後の接続や GUI の利用は保証されません。FileVault の解除経路は別途確認してください。
- 1Password の導入に個人のサインインは不要です。無人処理には別ユーザーと用途を限定した Service Account を用意し、トークンを Agent の環境変数、リポジトリ、Nix store や公開 CI に入れないでください。
- Nix の依存は `flake.lock`、Nix のインストーラー、Rex の DMG、Android CLI tools と Ubuntu 版 ChatGPT の初期配布物は SHA-256 で固定します。Homebrew、apt、App Store、Google の SDK パッケージは別の更新経路です。配布終了やハッシュ変更時は公式の配布元を確認して更新します。
- Nix 部分の復旧には `home-manager generations` で正常な世代を確認し、対応する世代の `activate` を専用ユーザーで実行します。共通アプリ、SDK、AVD、認証状態は巻き戻りません。

## 検証

```bash
bash tests/run.sh
bash scripts/nix.sh check --all-systems --no-build
bash scripts/nix.sh check
```

SHA-256 形式の Git リポジトリに対応するため、Nix には `flake.nix`、`flake.lock`、`home.nix` の 3 ファイルだけを一時ディレクトリから渡します。

オフラインテストはインストーラーをモック化し、再実行、破損したファイル、同意の拒否、既存データとの競合を確認します。CI は各 OS で Home Manager の 3 構成をビルドします。実機への適用、App Store の操作、エミュレーターの起動はテストに含まれません。
