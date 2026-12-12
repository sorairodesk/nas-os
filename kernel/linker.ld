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

/* .bss が伸びて boot info (0x50000〜) とページテーブル (0x70000) を踏まないことを
   リンク時に保証する。entry.asm は kmain より前に .bss をゼロ初期化するため、
   boot info と重なると kmain が読む前に消えてしまう。 */
ASSERT(__bss_end <= 0x50000, "bss too large: overlaps boot info at 0x50000")
