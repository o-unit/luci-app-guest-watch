# luci-app-guest-watch

[日本語](#日本語) | [English](#english)

---

## 日本語

### 概要
**luci-app-guest-watch** は、OpenWrtルーターのDHCPイベント（Hotplug）と `arping` による定期生存確認を組み合わせて、特定のWi-Fi端末（子どもの友人や来客など）の**入室・退室を自動検知し、登録された連絡先へメール通知するLuCIアプリケーション**です。

ルーターのWeb管理画面（LuCI）から、通知先メールアドレスや判定閾値、対象端末（MACアドレス）の追加・編集を直感的に行うことができます。

### 主な機能
* **DHCPイベント ＋ `arping` による高精度な入退室判定**
  * **入室猶予（通過誤検知の防止）**: Wi-Fi接続後、連続して生存確認が取れた場合のみ入室と判定し、家の前を通過しただけの誤検知を防ぎます。
  * **退室猶予（スリープ誤検知の防止）**: `arping`（L2レベル応答確認）と連続無応答カウントにより、スマートフォンの省電力スリープによる誤った退室通知を防ぎます。
  * **クールタイム制御**: 退室確定後、一定時間内の再入室通知を抑止します（玄関先での立ち話等による通知連発の防止）。
* **未登録端末の検知通知**
  * 指定したDHCPプール範囲にリスト未登録の端末が接続した際、管理者（自宅の親）へ通知を送ることができます。
* **夜間サイレントモード（`--no-notify`）**
  * `cron` と組み合わせることで、夜間はメール通知を行わずに在室状態の維持（お泊まり会対応）や状態リセット（深夜帰宅対応）のみを行えます。
* **LuCI Web UI による一元管理**
  * 現在DHCPリース中の端末一覧（MACアドレス・IP・ホスト名）をプルダウンから選択して簡単に登録できます。

### 動作要件
* OpenWrt 25.12 以降（`apk` パッケージマネージャー対応環境）
* `arping`
* `msmtp` および `ca-bundle`（外部SMTPサーバー経由でのメール送信に使用）

### コミュニケーション・Issue / PR について
* 本リポジトリにおけるやり取り（Issue、Pull Request、ディスカッション等）の**第一言語は日本語**です。
* **英語でのご連絡・ご質問も歓迎します**が、作者側は翻訳ツールを介しての対応となるため、ニュアンスの食い違いや正確な回答・サポートができない場合があります。あらかじめご了承ください。

---

## English

### Overview
**luci-app-guest-watch** is a LuCI application for OpenWrt that detects the arrival and departure of specific Wi-Fi devices (such as children's friends or guests) by combining DHCP Hotplug events with periodic Layer-2 alive checks via `arping`, and sends email notifications to registered recipients.

All settings—including recipient email addresses, detection thresholds, and target devices (MAC addresses)—can be easily configured via the OpenWrt LuCI web interface.

### Key Features
* **Accurate Presence Detection (DHCP Hotplug + `arping`)**
  * **Arrival Grace Period**: Confirms arrival only after consecutive `arping` responses, preventing false positives from passersby outside the house.
  * **Departure Grace Period**: Uses L2 `arping` probes and consecutive failure thresholds to prevent false departure alerts caused by smartphone deep sleep.
  * **Cooldown Control**: Suppresses duplicate arrival notifications for a configurable period after a device departs.
* **Unknown Device Alerts**
  * Optionally notifies the administrator when an unregistered MAC address receives an IP within the guest DHCP pool.
* **Nighttime Silent Mode (`--no-notify`)**
  * When scheduled via `cron`, updates presence states silently without sending emails during nighttime hours (supporting both late departures and overnight stays).
* **LuCI Web Interface**
  * Allows selecting currently active DHCP lease clients (MAC, IP, Hostname) directly from a dropdown list.

### Requirements
* OpenWrt 25.12 or later (with `apk` package manager)
* `arping`
* `msmtp` and `ca-bundle` (for sending emails via an external SMTP relay)

### Communication Policy (Issues & Pull Requests)
* **Japanese is the primary language** for all communication in this repository (Issues, Pull Requests, Discussions, etc.).
* **English is also welcome**; however, please note that the author communicates using translation tools, which may occasionally result in misunderstandings or imprecise responses. Thank you for your understanding.

---

## License
This project is licensed under the **Apache License 2.0** (or **MIT License**) - see the [LICENSE](LICENSE) file for details.
