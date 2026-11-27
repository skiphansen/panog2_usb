.PHONY: help build_all prog_fpga clean_all start_console run load sim

INIT_APP := fw/usb_test

help:
	@echo "Usage:"
	@echo "   A Rev C Pano (xc6slx100) is required, PLATFORM defaults to pano-g2-c"
	@echo
	@echo "      make load      - load bit stream directly into FPGA"
	@echo "      make run       - load bit stream and prebuilt usb_test, start console"
	@echo "      make prog_fpga - program SPI flash"
	@echo "      make build_all - rebuild bitstream from sources (needs ISE 14.7)"
	@echo "      make start_console (bit stream must be loaded)"
	@echo "      make sim       - simulation checks (needs Icarus Verilog)"
	@echo
	@echo "   other make targets: clean_all"

build_all:
	make -C $(INIT_APP) init_image
	make -C fpga

prog_fpga:
	make -C fpga prog_fpga

clean_all:
	make -C $(INIT_APP) clean
	make -C fpga clean

start_console:
	make -C $(INIT_APP) start_console

run:
	make -C $(INIT_APP) load
	make -C $(INIT_APP) run_prebuilt

load:
	make -C $(INIT_APP) load

sim:
	make -C sim all
