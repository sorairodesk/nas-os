/* カーネル配置: 物理 0x10000 (ブートローダの読み込み先と一致させる) */
ENTRY(_start)

SECTIONS {
    . = 0x10000;
    .text : {
        *(.text)
    }
    .rodata : {
        *(.rodata)
    }
    .data : {
        *(.data)
    }
    .bss : {
        *(.bss)
        *(COMMON)
    }
}
