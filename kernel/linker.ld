/* カーネル配置: 物理 0x10000 (ブートローダの読み込み先と一致させる) */
ENTRY(_start)

SECTIONS {
    . = 0x10000;
    .text : {
        *(.text .text.*)
    }
    .rodata : {
        *(.rodata .rodata.*)
    }
    .data : {
        *(.data .data.*)
    }
    .bss : {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        __bss_end = .;
    }
}

/* .bss が伸びてページテーブル (0x70000) を踏まないことをリンク時に保証する */
ASSERT(__bss_end <= 0x70000, "bss too large: overlaps page tables at 0x70000")
