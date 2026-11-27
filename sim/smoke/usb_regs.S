# Bare metal smoke test for sim/tb_top.v: the CPU reads and writes
# usbh_host registers through axil_cdc, and probes an unused slot.
# Results go to RAM at 0x1000 where the testbench checks them.
    .section .text
    .globl _start
_start:
    la   t0, trap
    csrw mtvec, t0
    li   t4, 0x1000
    li   t0, 0x96000000      # CONFIG_USB_BASE (ext2)

    li   t1, 0xA5
    sw   t1, 0x10(t0)        # USB_IRQ_MASK, bits 3:0 implemented
    lw   t2, 0x10(t0)
    sw   t2, 0(t4)           # expect 0x5

    li   t1, 0x0F
    sw   t1, 0x10(t0)
    lw   t2, 0x10(t0)
    sw   t2, 4(t4)           # expect 0xF

    li   t1, 0xFE
    sw   t1, 0x00(t0)        # USB_CTRL (SOF off, PHY bits set)
    lw   t2, 0x00(t0)
    sw   t2, 8(t4)           # expect 0xFE

    li   t0, 0x95000000      # ext1: unused, answers SLVERR
    sw   zero, 12(t4)
    lw   t2, 0(t0)           # must trap (load access fault), not hang

    li   t1, 0x600DF00D
    sw   t1, 16(t4)          # done marker
1:  j    1b

# Record mcause at 0x100C and skip the faulting instruction
trap:
    csrr t5, mcause
    sw   t5, 12(t4)          # expect 5 (load access fault)
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    mret
