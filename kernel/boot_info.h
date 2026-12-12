// nas-os boot info: ブートローダからカーネルへ渡す起動時情報。
// 配置は boot/boot.asm と一致させること (asm 側がこの構造体を直接書く)。
// フィールドを追加する場合は asm 側と同時に変え、エントリ配列の置き場
// (E820_ENTRIES_ADDR) と重ならないようにする。
#ifndef NAS_OS_BOOT_INFO_H
#define NAS_OS_BOOT_INFO_H

#include <stdint.h>

#define BOOT_INFO_MAGIC 0x4F53414EU  // 'NASO' (リトルエンディアンで N,A,S,O)

// int 15h EAX=E820h が返す 1 エントリ (24 バイト刻み)。
// BIOS が 20 バイトしか返さない場合、acpi_attrs は不定になる。カーネルは使わない。
struct e820_entry {
    uint64_t base;
    uint64_t length;
    uint32_t type;        // 1 = usable
    uint32_t acpi_attrs;
};

struct boot_info {
    uint32_t magic;            // BOOT_INFO_MAGIC
    uint32_t version;          // 1
    uint32_t mmap_count;       // E820 エントリ数 (最大 32)
    uint32_t mmap_entry_size;  // 24
    uint64_t mmap_addr;        // E820 エントリ配列の物理アドレス
    uint64_t kernel_size;      // ブートローダが読み込んだバイト数 (セクタ数分)
    uint32_t boot_drive;       // BIOS が渡した起動ドライブ番号
    uint32_t reserved;
};

#endif
