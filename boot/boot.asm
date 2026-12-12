; nas-os ブートローダ
; BIOS が 0x7C00 に読み込む 512 バイトのブートセクタ。
; 役割は「カーネルをディスクから読み、メモリマップ (E820) を取得して boot info に載せ、
; 64bit ロングモードへ移ってカーネルへ渡す」こと。ファイルシステムやデバイス判別は
; Stage 2 以降で扱う。ブートセクタは 510 バイトに収める必要があり、残りはわずか。
; 機能を足すときはアセンブル後の空きバイト数を確かめること。

[BITS 16]
[ORG 0x7C00]

KERNEL_LOAD_SEG   equ 0x1000        ; カーネル配置先 = 物理 0x10000
KERNEL_SECTORS    equ 128           ; 読み込むセクタ数 (128 * 512 = 64KiB まで)
SECTORS_PER_READ  equ 64            ; 1回の int 13h AH=42h で読むセクタ数 (32KiB)
DAP_ADDR          equ 0x7E00        ; Disk Address Packet 置き場 (ブートセクタ直後の空き領域)
BOOT_INFO_ADDR    equ 0x50000       ; boot info 構造体置き場 (カーネル・ページテーブルと重ならない空き領域)
E820_ENTRIES_ADDR equ 0x50100       ; E820 エントリ配列置き場 (boot info の直後)
E820_MAX_ENTRIES  equ 32            ; 収集する E820 エントリの上限
PAGE_TABLE_ADDR   equ 0x70000       ; ページテーブル配置先 (空き領域)

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00                  ; スタックはブートセクタ直下へ伸ばす
    sti
    mov [boot_drive], dl            ; BIOS が渡す起動ドライブ番号を保存

    ; --- カーネル読み込み (BIOS int 13h AH=42h, LBA) ---
    ; CHS だとトラック/ヘッドを跨ぐ計算が要るため、LBA で 64 セクタずつ読む。
    ; 1回あたり 127 セクタを超えると失敗する BIOS があるため、64 セクタずつに分ける。
    ; DAP (Disk Address Packet, 16 バイト) を 0x7E00 に作る。
    xor ax, ax
    mov ds, ax
    mov si, DAP_ADDR
    mov byte [si], 0x10             ; DAP サイズ = 16
    mov byte [si + 1], 0
    mov word [si + 2], SECTORS_PER_READ
    mov word [si + 4], 0            ; バッファオフセット = 0
    mov word [si + 6], KERNEL_LOAD_SEG
    mov dword [si + 8], 1           ; 開始 LBA = 1 (LBA 0 がこのブートセクタ)
    mov dword [si + 12], 0
    xor bx, bx                      ; チャンク番号
.load_loop:
    mov ah, 0x42                    ; Extended Read Sectors
    mov dl, [boot_drive]
    mov si, DAP_ADDR
    int 0x13
    jc disk_error
    inc bx
    cmp bx, KERNEL_SECTORS / SECTORS_PER_READ
    jae .load_done
    mov si, DAP_ADDR                ; int 13h が SI を壊す場合に備えて載せ直す
    add word [si + 6], 0x800        ; バッファセグメント +32KiB
    add dword [si + 8], SECTORS_PER_READ
    jmp .load_loop
.load_done:

    ; 起動確認マーカー: ここまで来たら 'B' をシリアルへ出す。
    ; 画面のない環境でも「読み込みまでは通った」ことが分かるようにするための最小限の印。
    mov dx, 0x3F8
    mov al, 'B'
    out dx, al
    ; 読み込み確認: 先頭バイトがカーネル入口 (0xBC) でなければ 'X' を出して知らせる
    mov ax, KERNEL_LOAD_SEG
    mov es, ax
    mov al, [es:0]
    cmp al, 0xBC
    je .load_ok
    mov dx, 0x3F8
    mov al, 'X'
    out dx, al
    ; 先頭バイトが違う = 読み込めたものが想定と違うので、実行を続けず停止する
.load_bad:
    hlt
    jmp .load_bad
.load_ok:

    ; --- E820 メモリマップ取得 (int 15h EAX=E820h) ---
    ; カーネルへ渡す boot info の材料。BIOS 呼び出しなのでロングモード移行前に行う。
    ; エントリは 24 バイト刻みで 0x50100 から並べる。BIOS が 20 バイトしか返さない
    ; 場合、エントリ末尾 4 バイト (acpi_attrs) は不定になるが、カーネルは使わない。
    ; ES は E820 呼び出しで保存される前提 (OSDev の作例と同様) で、毎回載せ直さない。
    ; 取得に失敗した場合は集めた分だけ渡す (0 件もありうる)。その場合はカーネル側が
    ; エントリ数 0 をシリアルへ出し、メモリ管理の前提が無いことが分かるようにする。
    mov ax, 0x5000
    mov es, ax
    xor ebx, ebx                    ; 継続値
    mov word [e820_count], 0
    mov di, 0x0100
.e820_loop:
    mov eax, 0xE820
    mov ecx, 24
    mov edx, 0x534D4150             ; 'SMAP'
    int 0x15
    jc .e820_done
    cmp eax, 0x534D4150
    jne .e820_done
    inc word [e820_count]           ; このエントリを採用 (ECX は返却値で壊れるため回数はメモリで数える)
    add di, 24
    cmp word [e820_count], E820_MAX_ENTRIES
    jae .e820_done                  ; 上限に達したら打ち切る
    test ebx, ebx
    jz .e820_done                   ; 継続値 0 = 最後
    jmp .e820_loop
.e820_done:

    ; --- boot info 構造体を 0x50000 に作る (kernel/boot_info.h と配置を合わせる) ---
    ; 40 バイトのヘッダを先にゼロクリアし、0 でないフィールドだけ書く。
    ; rep stosd の方向を前に固定する (BIOS の DF 状態に依存しない)。
    ; 以降のページテーブル消去の rep stosd もこの cld を前提にする。
    cld
    mov ax, 0x5000
    mov es, ax
    xor di, di
    xor eax, eax
    mov ecx, 10
    rep stosd
    xor di, di
    mov dword [es:di + 0], 0x4F53414E  ; magic 'NASO'
    mov dword [es:di + 4], 1           ; version
    movzx eax, word [e820_count]
    mov dword [es:di + 8], eax         ; mmap_count
    mov dword [es:di + 12], 24         ; mmap_entry_size
    mov dword [es:di + 16], E820_ENTRIES_ADDR
    mov dword [es:di + 24], KERNEL_SECTORS * 512  ; kernel_size (読み込んだセクタ数分)
    movzx eax, byte [boot_drive]
    mov dword [es:di + 32], eax        ; boot_drive

    ; --- A20 ライン有効化 (高速ゲート, ポート 0x92) ---
    in al, 0x92
    or al, 0x02
    out 0x92, al

    ; --- ページテーブル構築: 先頭 1GiB を 2MiB ページでアイデンティティマップ ---
    ; カーネルもスタックも物理アドレスのまま扱えるので、Stage 0 ではこれで足りる。
    ; 注意: rep stosd の書き込み先は ES:EDI。ディスク読み込みで使った ES=0x1000 が
    ; 残っていると別の場所を消してテーブルがゴミだらけになるため、ES を 0 に戻してから消す。
    xor ax, ax
    mov es, ax
    mov edi, PAGE_TABLE_ADDR
    xor eax, eax
    mov ecx, 3 * 4096 / 4           ; PML4 + PDPT + PD の 3 ページ分をゼロクリア
    rep stosd

    ; 16bit モードでは絶対アドレス指定が 16bit に切り詰められるため、
    ; ページテーブルへの書き込みは edi 経由で行う。
    mov edi, PAGE_TABLE_ADDR
    mov eax, PAGE_TABLE_ADDR + 0x1000 + 0x03   ; PML4[0] -> PDPT (Present|Writable)
    mov [edi], eax
    mov eax, PAGE_TABLE_ADDR + 0x2000 + 0x03   ; PDPT[0] -> PD
    mov [edi + 0x1000], eax

    lea edi, [edi + 0x2000]                    ; PD: 2MiB * 512 = 1GiB
    mov eax, 0x00000083                        ; Present|Writable|LargePage
    mov ecx, 512
.fill_pd:
    mov [edi], eax
    add eax, 0x200000
    add edi, 8
    loop .fill_pd

    ; --- GDT 読み込み ---
    cli
    lgdt [gdt_descriptor]

    ; --- ロングモード移行: CR3 -> PAE -> EFER.LME -> ページング有効化 ---
    mov eax, PAGE_TABLE_ADDR
    mov cr3, eax

    mov eax, cr4
    or eax, 1 << 5                             ; CR4.PAE
    mov cr4, eax

    mov ecx, 0xC0000080                        ; EFER MSR
    rdmsr
    or eax, 1 << 8                             ; LME
    wrmsr

    mov eax, cr0
    ; CR0.PE と CR0.PG は同時に立てる。PG だけを実モードで立てると #GP になるため、
    ; PE|PG の同時有効化でそのままロングモードへ入るのが定石。
    or eax, (1 << 31) | (1 << 0)
    mov cr0, eax

    ; 確認マーカー: ページング有効化まで到達したら 'M' を出す
    mov dx, 0x3F8
    mov al, 'M'
    out dx, al

    jmp 0x08:long_mode_entry                   ; 64bit コードセグメントへ far jump

disk_error:
    ; 読み込み失敗時は 'E' をシリアルへ出して停止する。
    mov dx, 0x3F8
    mov al, 'E'
    out dx, al
.hang:
    hlt
    jmp .hang

[BITS 64]
long_mode_entry:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x90000
    mov rdi, BOOT_INFO_ADDR         ; カーネルへ boot info のポインタを RDI で渡す
    jmp 0x10000                     ; カーネル先頭 (entry.asm) へ

boot_drive db 0
e820_count dw 0

; --- GDT: null / 64bit code / data の最小構成 ---
align 8
gdt_start:
    dq 0x0000000000000000                      ; null
    dq 0x00AF9A000000FFFF                      ; code: L=1, Present, Executable/Readable
    dq 0x00CF92000000FFFF                      ; data: Present, Writable (L ビットは立てない)
gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

times 510 - ($ - $$) db 0
dw 0xAA55                                      ; ブートシグネチャ
