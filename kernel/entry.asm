; カーネル入口。ブートローダから 64bit ロングモードでここへ飛んでくる。
; C 側 (kmain) が使える最小環境だけ整えて渡す。

[BITS 64]
global _start
extern kmain

section .text
_start:
    mov rsp, 0x90000        ; スタックは 0x90000 に置く (ブートローダと合意済み)
    xor rbp, rbp
    ; 起動確認マーカー: ロングモードでカーネル先頭に到達したら 'K' を出す。
    ; シリアル初期化は kmain 側だが、ポートへの直接出力は初期化前でも受け付けられる。
    mov dx, 0x3F8
    mov al, 'K'
    out dx, al
    call kmain

    ; kmain から戻ることは想定しない。戻ったら割り込みを止めて停止する。
.hang:
    cli
    hlt
    jmp .hang

; 実行可能スタックが要らないことをリンカへ明示する
section .note.GNU-stack noalloc noexec nowrite progbits
