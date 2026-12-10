; nas-os Stage 0 ブートローダ
; BIOS が 0x7C00 に読み込む 512 バイトのブートセクタ。
; 役割は「カーネルをディスクから読み、64bit ロングモードへ移って渡す」ことだけに絞る。
; ファイルシステムやデバイス判別は Stage 2 以降で扱う。

[BITS 16]
[ORG 0x7C00]

KERNEL_LOAD_SEG   equ 0x1000        ; カーネル配置先 = 物理 0x10000
KERNEL_SECTORS    equ 32            ; 読み込むセクタ数 (32 * 512 = 16KiB まで)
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

    ; --- カーネル読み込み (BIOS int 13h, CHS は先頭トラック固定で十分) ---
    mov ax, KERNEL_LOAD_SEG
    mov es, ax
    xor bx, bx
    mov ah, 0x02                    ; Read Sectors
    mov al, KERNEL_SECTORS
    mov ch, 0                       ; シリンダ 0
    mov cl, 2                       ; セクタ 2 から (セクタ 1 がこのブートセクタ)
    mov dh, 0                       ; ヘッド 0
    mov dl, [boot_drive]
    int 0x13
    jc disk_error

    ; 起動確認マーカー: ここまで来たら 'B' をシリアルへ出す。
    ; 画面のない環境でも「読み込みまでは通った」ことが分かるようにするための最小限の印。
    mov dx, 0x3F8
    mov al, 'B'
    out dx, al
    ; 読み込み確認: 先頭バイトがカーネル入口 (0xBC) でなければ 'X' を出して知らせる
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
    cld                             ; rep stosd の方向を前に固定する (BIOS の DF 状態に依存しない)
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
    jmp 0x10000                                ; カーネル先頭 (entry.asm) へ

boot_drive db 0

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
