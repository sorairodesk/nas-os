# nas-os

完全に自作の OS を作る練習プロジェクト。使えるようになれば NAS OS にする想定で進める。

![QEMU で起動した Stage 0 カーネルの画面](docs/boot-qemu.png)

QEMU の画面キャプチャ。カーネルが VGA テキスト画面を消去して、起動メッセージを
表示したところ (Stage 0)。

## 段階計画

| Stage | 内容 | 状態 |
| --- | --- | --- |
| 0 | BIOS ブート → 64bit ロングモード → シリアル/VGA へ文字列出力 | 実装済み (QEMU でシリアル出力と VGA 表示を確認済み。実機は未確認) |
| 1 | 割り込み・メモリ管理・タスク・シェル | 着手（ブート情報の受け渡しまで。割り込み・メモリ管理・タスク・シェルは未着手） |
| 2 | ストレージ + ファイルシステム | 未着手 |
| 3 | ネットワーク (TCP/IP) | 未着手 (最大の壁の 1 つ) |
| 4 | ファイル共有 (SMB 等) | 未着手 (SMB 完全自作は非現実的という前提で方式は未定) |

## Stage 0 の構成

- `boot/boot.asm` — BIOS ブートセクタ (512B)。カーネルを LBA 読み込み (int 13h AH=42h)
  で物理 0x10000 へ読み込み（最大 64KiB）、int 15h E820h でメモリマップを取得して
  boot info 構造体（0x50000）に載せ、ページテーブル（先頭 1GiB を 2MiB ページで
  アイデンティティマップ）と GDT を用意してロングモードへ移行する。
- `kernel/entry.asm` — カーネル入口。スタックを整え、ブートローダから RDI で受け取った
  boot info ポインタを `kmain` の第1引数に載せて呼ぶ。
- `kernel/kernel.c` — COM1 シリアル初期化と文字列出力、VGA テキストへの表示。
  boot info の magic を確認し、E820 の要約（エントリ数と usable 合計）をシリアルへ出す。
- `kernel/boot_info.h` — ブートローダとカーネルで共有する boot info 構造体の定義。
  配置は `boot/boot.asm` と一致させること。
- `kernel/linker.ld` — カーネルを物理 0x10000 に配置するリンカスクリプト。
- `Makefile` — ビルドと QEMU での確認 (`make check` でシリアルログを採取)。

## ビルドと確認

必要なもの: `nasm`, `gcc`, `ld`, `objcopy` (binutils), `qemu-system-x86_64`, `make`

```sh
make        # build/os.img を作る
make check  # QEMU ヘッドレスで起動し、build/serial.log にシリアル出力を採取する
make run    # QEMU (画面あり) で起動する
```

## 確認済みの範囲

- 確認環境は QEMU (qemu-system-x86_64) のみ。実機では未検証。
- 起動確認はシリアル出力 (COM1) のログ採取と、QEMU の画面キャプチャ
  (冒頭の画像) で行っている。

## ライセンス

未設定 (LICENSE ファイルは置いていない)。
