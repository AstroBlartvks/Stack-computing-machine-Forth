#define BRAM_BASE                0x00000000
#define BRAM_END                 0x00000FFF
#define BRAM_WORDS               0x00001000
#define BRAM_BYTES               0x00004000
#define SDRAM_BASE               0x00001000
#define SDRAM_END                0x00200FFF
#define SDRAM_WORDS              0x00200000
#define SDRAM_BYTES              0x00800000
#define MMIO_BASE                0xFFFF0000
#define MMIO_END                 0xFFFFFFFF

#define WORD_BYTES               4
#define WORD_BITS                32

#define UART_BASE                0xFFFF0000
#define IN_PORT                  0xFFFF0000
#define IN_STATUS                0xFFFF0001
#define OUT_PORT                 0xFFFF0002
#define OUT_STATUS               0xFFFF0003

#define TIMER_BASE               0xFFFF0100
#define MTIME_LO                 0xFFFF0100
#define MTIME_HI                 0xFFFF0101
#define MTIMECMP_LO              0xFFFF0102
#define MTIMECMP_HI              0xFFFF0103

#define CTX_BASE                 0xFFFF0200
#define CTX_ADDR                 0xFFFF0200
#define CTX_DATA                 0xFFFF0201
#define CTX_ERROR                0xFFFF0202
#define MCTX                     0xFFFF0203

#define CTX_COUNT                4
#define USER_CTX_COUNT           3
#define STACK_DEPTH              256
#define KERNEL_CTX               0
#define USER_CTX_1               1
#define USER_CTX_2               2
#define USER_CTX_3               3
#define CTX_SHIFT                10
#define CTX_STRIDE               1024

#define CTX0_BASE                0x00000000
#define CTX1_BASE                0x00000400
#define CTX2_BASE                0x00000800
#define CTX3_BASE                0x00000C00

#define CTX_TOS                  0
#define CTX_NOS                  1
#define CTX_TORS                 2
#define CTX_DSP                  3
#define CTX_RSP                  4
#define CTX_PC                   5
#define CTX_PTBR                 6
#define CTX_MSTATUS              7
#define CTX_MCAUSE               8
#define CTX_MTVAL                9
#define CTX_MSCRATCH             10
#define CTX_DSTACK               16
#define CTX_RSTACK               272
#define CTX_WORDS                528
#define CTX_BYTES                2112

#define CSR_MSTATUS              0
#define CSR_MEPC                 1
#define CSR_MTVEC                2
#define CSR_MSCRATCH             3
#define CSR_MCAUSE               4
#define CSR_PTBR                 5
#define CSR_MTVAL                6

#define MSTATUS_MPP              1
#define MSTATUS_MIE              2
#define MSTATUS_MTIE             8
#define USER_MODE                0
#define MACHINE_MODE             1

#define CAUSE_ILLEGAL            2
#define CAUSE_TIMER              7
#define CAUSE_ECALL_USER         8
#define CAUSE_ECALL_MACHINE      11
#define CAUSE_INST_PAGE_FAULT    12
#define CAUSE_LOAD_PAGE_FAULT    13
#define CAUSE_STORE_PAGE_FAULT   15

#define PAGE_WORDS               64
#define PAGE_BYTES               256
#define PAGE_SHIFT               6
#define PAGE_OFFSET_MASK         0x3F
#define PAGE_BASE_MASK           0xFFFFFFC0
#define PT_ENTRIES               64
#define PT_LEVELS                4
#define SDRAM_PAGES              32768
#define BRAM_PAGES               64

#define PTBR_ENABLE              1
#define PTBR_FOUR_LEVEL          2
#define PTBR_DISABLED            0
#define PTBR_SINGLE              1
#define PTBR_MULTI               3
#define PTBR_BASE_MASK           0xFFFFFFC0

#define PTE_V                    0x00000001
#define PTE_L                    0x00000002
#define PTE_R                    0x00000004
#define PTE_W                    0x00000008
#define PTE_X                    0x00000010
#define PTE_U                    0x00000020
#define PTE_FLAGS_MASK           0x0000003F
#define PTE_PPN_MASK             0xFFFFFFC0
#define PTE_TABLE                0x00000001
#define PTE_USER_R               0x00000027
#define PTE_USER_RW              0x0000002F
#define PTE_USER_X               0x00000033
#define PTE_USER_RX              0x00000037
#define PTE_USER_RWX             0x0000003F
#define PTE_KERNEL_R             0x00000007
#define PTE_KERNEL_RW            0x0000000F
#define PTE_KERNEL_RX            0x00000017
#define PTE_KERNEL_RWX           0x0000001F
