.PHONY: check-deps build verify clean

check-deps:
	@./scripts/check-deps.sh

build:
	@./scripts/build-image.sh

verify:
	@./scripts/verify-qemu.sh

clean:
	rm -rf build
