// nas-os Stage 0 カーネル本体
// 目的は「起動したことを外へ示す」ことだけ。
// 確認経路は 2 つ: シリアル (QEMU ヘッドレスでログ採取できる主経路) と
// VGA テキストメモリ (実機・画面あり QEMU での目視確認用)。

#include <stdint.h>
#include <stddef.h>

#include "boot_info.h"

// --- ポート I/O (この段階ではシリアル送信に必要な分だけ) ---
static inline void outb(uint16_t port, uint8_t value) {
    __asm__ volatile("outb %0, %1" : : "a"(value), "Nd"(port));
}
static inline uint8_t inb(uint16_t port) {
    uint8_t value;
    __asm__ volatile("inb %1, %0" : "=a"(value) : "Nd"(port));
    return value;
}

// --- シリアル COM1 (0x3F8): 115200bps / 8N1 ---
#define SERIAL_COM1 0x3F8

static void serial_init(void) {
    outb(SERIAL_COM1 + 1, 0x00);  // 割り込み無効
    outb(SERIAL_COM1 + 3, 0x80);  // DLAB 有効 (ボーレート設定)
    outb(SERIAL_COM1 + 0, 0x01);  // 分周比 1 = 115200bps
    outb(SERIAL_COM1 + 1, 0x00);
    outb(SERIAL_COM1 + 3, 0x03);  // 8bit / パリティなし / ストップ1
    outb(SERIAL_COM1 + 2, 0xC7);  // FIFO 有効・クリア
    outb(SERIAL_COM1 + 4, 0x0B);  // DTR / RTS / OUT2
}

static void serial_putc(char c) {
    // 送信保持レジスタが空くまで待つ (Line Status の bit5)
    while ((inb(SERIAL_COM1 + 5) & 0x20) == 0) {
    }
    outb(SERIAL_COM1, (uint8_t)c);
}

static void serial_write(const char *s) {
    for (size_t i = 0; s[i] != '\0'; i++) {
        if (s[i] == '\n') {
            serial_putc('\r');
        }
        serial_putc(s[i]);
    }
}

static void serial_put_u64(uint64_t value) {
    // uint64_t の最大値は 10 進 20 桁。下の桁から溜めて逆順に出す。
    char digits[20];
    int digit_count = 0;
    if (value == 0) {
        serial_putc('0');
        return;
    }
    while (value > 0) {
        digits[digit_count++] = (char)('0' + (value % 10));
        value /= 10;
    }
    while (digit_count > 0) {
        serial_putc(digits[--digit_count]);
    }
}

// --- VGA テキスト (0xB8000, 80x25) ---
// BIOS の表示が残っていると自カーネルの文字列と重なって読めないため、
// 書く前に画面全体を空白で消してから先頭行へ書く。
static void vga_clear(void) {
    volatile uint16_t *vga = (volatile uint16_t *)0xB8000;
    for (size_t i = 0; i < 80 * 25; i++) {
        vga[i] = (uint16_t)' ' | (0x0F << 8);
    }
    // ハードウェアカーソルを消す (BIOS のカーソル残りが画面に残らないように。
    // CRTC レジスタ 0x0A の bit5 がカーソル無効)
    outb(0x3D4, 0x0A);
    outb(0x3D5, 0x20);
}

static void vga_write(const char *s) {
    volatile uint16_t *vga = (volatile uint16_t *)0xB8000;
    for (size_t i = 0; s[i] != '\0'; i++) {
        vga[i] = (uint16_t)(uint8_t)s[i] | (0x0F << 8);  // 白 (明) / 黒背景
    }
}

void kmain(const struct boot_info *info) {
    const char *msg = "nas-os Stage 0: kernel booted (x86_64 long mode)\n";

    serial_init();
    serial_write(msg);
    serial_write("serial: COM1 OK\n");
    if (info != NULL && info->magic == BOOT_INFO_MAGIC &&
        info->mmap_entry_size != 0) {
        // E820 の要約: エントリ数と usable (type 1) の合計サイズ。
        // mmap_addr は identity map 済みの物理アドレスなのでそのまま読める。
        uint64_t usable = 0;
        for (uint32_t entry_index = 0; entry_index < info->mmap_count; entry_index++) {
            const struct e820_entry *entry = (const struct e820_entry *)(uintptr_t)(
                info->mmap_addr + (uint64_t)entry_index * info->mmap_entry_size);
            if (entry->type == 1) {
                usable += entry->length;
            }
        }
        serial_write("boot info: OK, e820 entries ");
        serial_put_u64(info->mmap_count);
        serial_write(", usable ");
        serial_put_u64(usable / (1024 * 1024));
        serial_write(" MiB, kernel ");
        serial_put_u64(info->kernel_size);
        serial_write(" bytes loaded\n");
    } else {
        // magic 不一致 = ブートローダとカーネルの受け渡しが壊れている。
        // メモリ管理の前提が無いので E820 要約は出さず、起動だけ続ける。
        serial_write("boot info: BAD magic, e820 unavailable\n");
    }
    vga_clear();
    vga_write("nas-os Stage 0: kernel booted");

    // Stage 0 はここまで。割り込み・タスクは Stage 1 で扱う。
    for (;;) {
        __asm__ volatile("hlt");
    }
}
