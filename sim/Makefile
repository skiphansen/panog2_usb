###############################################################################
# Icarus Verilog checks (no Xilinx tools needed)
#
#   make cdc    - run the axil_cdc testbench over several clock ratios / seeds
#   make lint   - elaborate the whole design (top) with Xilinx primitive stubs
#                 (CPU_CLK=CPU_CLK_36MHZ / CPU_CLK_60MHZ for the other clocks)
#   make smoke  - run top with a tiny CPU program: reset sequencing and
#                 CPU -> axil_cdc -> usbh_host register access
###############################################################################
TOPDIR    := ..
CORES_DIR := $(TOPDIR)/cores
BUILD     := build
IVERILOG  ?= iverilog
VVP       ?= vvp

# Same source directories as fpga/Makefile
SRC_DIRS  = $(TOPDIR)/fpga
SRC_DIRS += $(CORES_DIR)/core_soc/src_v
SRC_DIRS += $(CORES_DIR)/dbg_bridge/src_v
SRC_DIRS += $(CORES_DIR)/cpu/riscv/core/riscv
SRC_DIRS += $(CORES_DIR)/cpu/riscv/top_tcm_wrapper
SRC_DIRS += $(CORES_DIR)/core_ulpi_wrapper/src_v
SRC_DIRS += $(CORES_DIR)/core_usb_host/src_v

# ram_wb.v is unused by top and only adds noise
DESIGN_SRCS = $(filter-out %/ram_wb.v,$(foreach d,$(SRC_DIRS),$(wildcard $(d)/*.v)))
INC_FLAGS   = $(foreach d,$(SRC_DIRS),-I$(d))

# CPU_CLK_44MHZ (pano-g2-c), CPU_CLK_36MHZ (pano-g2) or CPU_CLK_60MHZ
CPU_CLK    ?= CPU_CLK_44MHZ

# "S_HALF M_HALF SEED" triples: CPU 44.643 MHz / USB 60 MHz, CPU 36 MHz,
# CPU faster than USB, near-equal clocks
CDC_RUNS = 11.2:8.333:1 11.2:8.333:7 11.2:8.333:42 13.889:8.333:3 \
           4.0:8.333:5 8.3:8.333:11 8.333:8.4:13

.PHONY: all cdc lint smoke clean

all: cdc lint smoke

$(BUILD):
	mkdir -p $@

cdc: | $(BUILD)
	@set -e; for r in $(CDC_RUNS); do \
	  s=$${r%%:*}; rest=$${r#*:}; m=$${rest%%:*}; seed=$${rest#*:}; \
	  $(IVERILOG) -g2012 -DS_HALF=$$s -DM_HALF=$$m -DSEED=$$seed \
	    -o $(BUILD)/tb_axil_cdc.vvp tb_axil_cdc.v $(TOPDIR)/fpga/axil_cdc.v; \
	  $(VVP) -n $(BUILD)/tb_axil_cdc.vvp | tail -1; \
	done

lint: | $(BUILD)
	$(IVERILOG) -g2005 -Wall -Wno-timescale -D$(CPU_CLK) $(INC_FLAGS) \
	  -s top -o $(BUILD)/top.vvp xilinx_stubs.v $(DESIGN_SRCS)

# Bare metal test program, only needs binutils (no C library)
RISCV_PREFIX ?= $(if $(shell which riscv32-unknown-elf-as 2>/dev/null),riscv32-unknown-elf-,riscv64-unknown-elf-)

$(BUILD)/smoke.hex: smoke/usb_regs.S | $(BUILD)
	$(RISCV_PREFIX)as -march=rv32im_zicsr -mabi=ilp32 -o $(BUILD)/smoke.o $<
	$(RISCV_PREFIX)ld -m elf32lriscv -Ttext=0 -o $(BUILD)/smoke.elf $(BUILD)/smoke.o
	$(RISCV_PREFIX)objcopy -O binary $(BUILD)/smoke.elf $(BUILD)/smoke.bin
	od -An -v -tx4 -w4 $(BUILD)/smoke.bin | tr -d ' ' > $@

smoke: $(BUILD)/smoke.hex
	$(IVERILOG) -g2005 -Wno-timescale -D$(CPU_CLK) $(INC_FLAGS) \
	  -s tb_top -o $(BUILD)/tb_top.vvp tb_top.v xilinx_stubs.v $(DESIGN_SRCS)
	cd $(BUILD) && $(VVP) -n tb_top.vvp

clean:
	rm -rf $(BUILD)
