# windows-pc-optimizer

Windows 10/11 向けの、**安全重視・可逆**な PC 最適化スクリプト集です。
「診断（読み取り専用）→ バックアップ → 適用 → 検証 → いつでも復元」の流れで使います。

> ⚠️ **自己責任で使用してください。** 作者の環境（Windows 11 / ノートPC / RAM 6GB）向けに作ったものです。
> PowerShell の構文チェックと実機での全項目テストは行っていません。まず `Verify` / `Rollback` の中身を読んでから実行してください。

## 構成

| プラン | リスク | ファイル | 内容 |
|---|---|---|---|
| **S** | ほぼノーリスク | `Apply-PCOpt.ps1` / `Verify-PCOpt.ps1` / `Rollback-PCOpt.ps1` | ブラウザキャッシュ掃除（Cookie・ログインは対象外）、Chrome/Edge のバックグラウンド自動起動停止、Lenovo 販促タスク無効化、更新の P2P 配信停止 |
| **A** | 内容確認のうえ実施 | `Apply-PlanA.ps1` / `Verify-PlanA.ps1` / `Rollback-PlanA.ps1` | Wi‑Fi NIC 省電力オフ（**自動復旧ガード付き**）、NTFS 最終アクセス更新停止、Firefox エージェント無効化、任意で DNS 変更 (`-SetDNS`) / WSL メモリ制限 (`-WslCap`) |

## 使い方

**管理者 PowerShell** で、フルパスを指定して実行します（`.\` だと実行場所によって見つからないため）。

```powershell
# 適用（プランS）
powershell -ExecutionPolicy Bypass -File "C:\path\to\Apply-PCOpt.ps1"

# 検証
powershell -ExecutionPolicy Bypass -File "C:\path\to\Verify-PCOpt.ps1"

# 復元
powershell -ExecutionPolicy Bypass -File "C:\path\to\Rollback-PCOpt.ps1"
```

プランA も同様です（`-SetDNS` / `-WslCap` / `-NoNicPower` は任意スイッチ）。

## 安全設計

- 変更前に `%USERPROFILE%\PCOpt-Backup\<日時>\`（プランAは `PCOpt-Backup-A`）へ自動バックアップ
- ネットワーク設定の変更後は、ゲートウェイと `1.1.1.1` の ping を再計測し、切断・パケロス増・遅延悪化があれば**その項目だけ自動で元に戻す**
- 触らないもの: Windows Defender / ファイアウォール / Windows Update / セキュリティ機能、個人ファイル・Cookie・ログイン情報・パスワード、BIOS・オーバークロック
- 削除ではなく「無効化」を基本にし、可逆性を維持

## 注意

- ノートPCでは、NIC 省電力オフで待機時の消費電力がわずかに増えます（`-NoNicPower` で除外可）
- WSL 上で常時稼働する処理がある場合は `-WslCap` を付けないでください
- ソフト最適化では越えられない物理的な天井（RAM 容量、回線契約、有線/無線の差）があります。RAM 6GB の機種では増設が最も効きます
