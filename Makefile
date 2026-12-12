# nas-os Stage 0 ビルド
# 使い方:
#   make        イメージ build/os.img を作る
#   make run    QEMU (画面あり) で起動する
#   make check  QEMU ヘッドレスで起動し、シリアルログを build/serial.log に採取して表示する
#   make clean

NASM    ?= nasm
CC      ?= gcc
LD      ?= ld
QEMU    ?= qemu-system-x86_64

# カーネルはホスト用ランタイムに依存しない freestanding ビルドにする
# SSE/MMX はカーネル側で有効化していないので、コンパイラに使わせない
CFLAGS  := -std=c11 -ffreestanding -fno-stack-protector -fno-pic -m64 \
           -mno-red-zone -mno-sse -mno-sse2 -mno-mmx -Wall -Wextra -O2 -c
LDFLAGS := -nostdlib -T kernel/linker.ld

BUILD   := build
IMG     := $(BUILD)/os.img

.PHONY: all run check clean
all: $(IMG)

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/boot.bin: boot/boot.asm | $(BUILD)
	$(NASM) -f bin $< -o $@

$(BUILD)/kernel.bin: $(BUILD)/entry.o $(BUILD)/kernel.o kernel/linker.ld | $(BUILD)
	$(LD) $(LDFLAGS) -o $(BUILD)/kernel.elf $(BUILD)/entry.o $(BUILD)/kernel.o
	objcopy -O binary $(BUILD)/kernel.elf $@

$(BUILD)/entry.o: kernel/entry.asm | $(BUILD)
	$(NASM) -f elf64 $< -o $@

$(BUILD)/kernel.o: kernel/kernel.c | $(BUILD)
	$(CC) $(CFLAGS) $< -o $@

# イメージは「ブートセクタ + カーネル」を並べただけの raw 形式。
# ブートローダが読み込むのは KERNEL_SECTORS=128 セクタ (= 64KiB) まで。
# カーネルがそれを超えたら、黙って切り捨てずビルドを失敗させる。
$(IMG): $(BUILD)/boot.bin $(BUILD)/kernel.bin | $(BUILD)
	@test $$(stat -c%s $(BUILD)/kernel.bin) -le 65536 || \
		(echo "kernel.bin が 64KiB を超えています。boot.asm の KERNEL_SECTORS と Makefile の上限・truncate サイズを合わせて増やしてください"; exit 1)
	cat $(BUILD)/boot.bin $(BUILD)/kernel.bin > $@
	truncate -s 66048 $@

run: $(IMG)
	$(QEMU) -drive file=$(IMG),format=raw,if=ide,index=0 -serial stdio -m 128

check: $(IMG)
	rm -f $(BUILD)/serial.log
	-timeout 5 $(QEMU) -drive file=$(IMG),format=raw,if=ide,index=0 \
		-serial file:$(BUILD)/serial.log -display none -m 128 -no-reboot
	@echo "--- serial log ---"
	@cat $(BUILD)/serial.log
	@grep -q "kernel booted" $(BUILD)/serial.log && echo "CHECK: PASS" || (echo "CHECK: FAIL"; exit 1)

clean:
	rm -rf $(BUILD)
