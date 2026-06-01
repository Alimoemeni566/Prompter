all:
	nasm -f bin boot.asm -o sintax.bin
	dd if=/dev/zero of=sintax.flp bs=512 count=2880
	dd if=sintax.bin of=sintax.flp conv=notrunc
	mkdir -p iso/boot
	cp sintax.flp iso/boot/
