; カーネル入口。ブートローダから 64bit ロングモードでここへ飛んでくる。
; C 側 (kmain) が使える最小環境だけ整えて渡す。

[BITS 64]
global _start
extern kmain
extern __bss_start
extern __bss_end

section .text
_start:
    mov rsp, 0x90000        ; スタックは 0x90000 に置く (ブートローダと合意済み)
    mov rsi, rdi        ; boot info ポインタを退避する (.bss 初期化で RDI を使うため)
    ; 注意: 先頭命令は mov rsp, imm32 のままにしておくこと。
    ; ブートローダがカーネル先頭バイト 0xBC (mov rsp, imm32 のオペコード) で読み込みを確認している。
    xor rbp, rbp
    ; .bss をゼロ初期化する (C の初期値 0 のグローバル変数の前提を満たすため)
    cld                     ; rep stosb の方向を前に固定する (DF の状態に依存しない)
    mov rdi, __bss_start
    mov rcx, __bss_end
    sub rcx, rdi
    xor eax, eax
    rep stosb
    ; 起動確認マーカー: ロングモードでカーネル先頭に到達したら 'K' を出す。
    ; シリアル初期化は kmain 側だが、ポートへの直接出力は初期化前でも受け付けられる。
    mov dx, 0x3F8
    mov al, 'K'
    out dx, al
    mov rdi, rsi        ; boot info ポインタを kmain の第1引数に載せる
    call kmain

    ; kmain から戻ることは想定しない。戻ったら割り込みを止めて停止する。
.hang:
    cli
    hlt
    jmp .hang

; 実行可能スタックが要らないことをリンカへ明示する
section .note.GNU-stack noalloc noexec nowrite progbits
