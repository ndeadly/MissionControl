.text
module_base:
.set original_open, module_base + 0xd6a74
.set original_return, module_base + 0xd6aa8
.org 0xd6624
control_configured_part_10:
    mov x2, x23
    b original_open
    b control_configured_part_11
.org 0xd69d4
control_configured_part_7:
    b.ne config_return
    ldurh w9, [x23, #5]
    b control_configured_part_8
.org 0xd6a70
security_hook:
    b defer_interrupt
.org 0xd7434
control_configured_part_4:
    ldrh w9, [x23, #0x16]
    cbnz w9, config_return
    b control_configured_part_5
.org 0xd76e4
control_configured_part_5:
    ldur w9, [x23, #1]
    mov w11, #0x418c
    b control_configured_part_6
.org 0xd7784
config_ind_hook:
    bl control_configured
.org 0xd7894
config_cfm_hook:
    bl control_configured
.org 0xd7aa4
control_configured_part_6:
    movk w11, #0xfcf2, lsl #16
    cmp w9, w11
    b control_configured_part_7
.org 0xd7e54
control_configured_part_8:
    mov w11, #0xba28
    cmp w9, w11
    b control_configured_part_9
.org 0xd7e74
control_configured_part_9:
    b.ne config_return
    mov x20, x22
    b control_configured_part_10
.org 0xd82c4
control_configured_part_11:
    config_return:
    msr nzcv, x10
    ret
.org 0x1156ec
defer_interrupt_part_1:
    cmp w8, #6
    b.eq original_open
    b original_return
.org 0x11592c
control_configured:
    strb w8, [x23, #0x11]
    mrs x10, nzcv
    and w9, w8, #7
    cmp w9, #7
    b control_configured_part_3
.org 0x115a2c
control_configured_part_3:
    b.ne config_return
    ldrb w9, [x23, #0x10]
    cmp w9, #6
    b.ne config_return
    b control_configured_part_4
.org 0x115b0c
defer_interrupt:
    b.ne original_return
    ldur w8, [x2, #1]
    mov w9, #0x418c
    movk w9, #0xfcf2, lsl #16
    cmp w8, w9
    b.ne original_open
    ldurh w8, [x2, #5]
    mov w9, #0xba28
    cmp w8, w9
    b.ne original_open
    ldrb w8, [x2, #0x11]
    and w8, w8, #6
    b defer_interrupt_part_1
