import Foundation
import DebuggerCore

public struct MockFixture: Sendable {
    public let id: String
    public let title: String
    public let architecture: TargetArchitecture
    public let sourcePath: String
    public let sourceCode: String
    public let instructions: [DisassemblyInstruction]
    public let initialRegisters: [RegisterValue]
    public let initialMemoryBase: Address
    public let initialStackPointer: Address
    public let regions: [MemoryRegion]
}

public enum MockKernelFixtures {
    public static func fixture(id: String) -> MockFixture {
        switch id {
        case "x86_64-kernel-paging":
            return x86_64KernelPaging
        default:
            return aarch64KernelBoot
        }
    }

    public static let aarch64KernelBoot: MockFixture = {
        let path = "kernel/arch/aarch64/mmu.c"
        let src = """
        // AArch64 Kernel MMU Page Table Setup (QEMU virt cortex-a72)
        #include <stdint.h>
        #include "mmu.h"

        #define PTE_VALID   (1ULL << 0)
        #define PTE_TABLE   (1ULL << 1)
        #define PTE_AF      (1ULL << 10)
        #define PAGE_SIZE   0x1000ULL

        void mmu_map_range(uint64_t *l3_table, uint64_t phys_base, uint64_t page_count) {
            uint64_t idx = 0;
            uint64_t flags = PTE_VALID | PTE_TABLE | PTE_AF;

            while (idx < page_count) {
                uint64_t phys = phys_base + (idx * PAGE_SIZE);
                if (phys == 0) {
                    return;
                }
                l3_table[idx] = phys | flags;
                idx++;
            }

            asm volatile("dsb ishst; tlbi vmalle1is; dsb ish; isb");
        }
        """

        let insns: [DisassemblyInstruction] = [
            DisassemblyInstruction(address: Address(0xffff800000102400), opcodes: "fd 7b be a9", fullText: "stp x29, x30, [sp, #-0x20]!", functionName: "mmu_map_range", functionOffset: 0x00, sourceFile: path, sourceLine: 10),
            DisassemblyInstruction(address: Address(0xffff800000102404), opcodes: "fd 03 00 91", fullText: "mov x29, sp", functionName: "mmu_map_range", functionOffset: 0x04, sourceFile: path, sourceLine: 10),
            DisassemblyInstruction(address: Address(0xffff800000102408), opcodes: "e3 03 1f aa", fullText: "mov x3, xzr", functionName: "mmu_map_range", functionOffset: 0x08, sourceFile: path, sourceLine: 11, comment: "idx = 0"),
            DisassemblyInstruction(address: Address(0xffff80000010240c), opcodes: "64 80 80 d2", fullText: "mov x4, #0x403", functionName: "mmu_map_range", functionOffset: 0x0c, sourceFile: path, sourceLine: 12, comment: "PTE_VALID|TABLE|AF"),
            DisassemblyInstruction(address: Address(0xffff800000102410), opcodes: "7f 00 02 eb", fullText: "cmp x3, x2", functionName: "mmu_map_range", functionOffset: 0x10, sourceFile: path, sourceLine: 14, comment: "while (idx < page_count)"),
            DisassemblyInstruction(address: Address(0xffff800000102414), opcodes: "62 01 00 54", fullText: "b.hs 0xffff800000102440 <mmu_map_range+0x40>", functionName: "mmu_map_range", functionOffset: 0x14, sourceFile: path, sourceLine: 14),
            DisassemblyInstruction(address: Address(0xffff800000102418), opcodes: "25 30 03 8b", fullText: "add x5, x1, x3, lsl #12", functionName: "mmu_map_range", functionOffset: 0x18, sourceFile: path, sourceLine: 15, comment: "phys = phys_base + idx*4096"),
            DisassemblyInstruction(address: Address(0xffff80000010241c), opcodes: "45 01 00 b4", fullText: "cbz x5, 0xffff800000102444 <mmu_map_range+0x44>", functionName: "mmu_map_range", functionOffset: 0x1c, sourceFile: path, sourceLine: 16, comment: "guard null phys"),
            DisassemblyInstruction(address: Address(0xffff800000102420), opcodes: "a6 00 04 aa", fullText: "orr x6, x5, x4", functionName: "mmu_map_range", functionOffset: 0x20, sourceFile: path, sourceLine: 19, comment: "entry = phys | flags"),
            DisassemblyInstruction(address: Address(0xffff800000102424), opcodes: "06 78 23 f8", fullText: "str x6, [x0, x3, lsl #3]", functionName: "mmu_map_range", functionOffset: 0x24, sourceFile: path, sourceLine: 19, comment: "l3_table[idx] = entry"),
            DisassemblyInstruction(address: Address(0xffff800000102428), opcodes: "63 04 00 91", fullText: "add x3, x3, #0x1", functionName: "mmu_map_range", functionOffset: 0x28, sourceFile: path, sourceLine: 20, comment: "idx++"),
            DisassemblyInstruction(address: Address(0xffff80000010242c), opcodes: "7f 00 02 eb", fullText: "cmp x3, x2", functionName: "mmu_map_range", functionOffset: 0x2c, sourceFile: path, sourceLine: 14),
            DisassemblyInstruction(address: Address(0xffff800000102430), opcodes: "43 ff ff 54", fullText: "b.lo 0xffff800000102418 <mmu_map_range+0x18>", functionName: "mmu_map_range", functionOffset: 0x30, sourceFile: path, sourceLine: 14, comment: "loop back"),
            DisassemblyInstruction(address: Address(0xffff800000102434), opcodes: "9f 3a 03 d5", fullText: "dsb ishst", functionName: "mmu_map_range", functionOffset: 0x34, sourceFile: path, sourceLine: 23),
            DisassemblyInstruction(address: Address(0xffff800000102438), opcodes: "1f 83 08 d5", fullText: "tlbi vmalle1is", functionName: "mmu_map_range", functionOffset: 0x38, sourceFile: path, sourceLine: 23, comment: "flush EL1 TLB"),
            DisassemblyInstruction(address: Address(0xffff80000010243c), opcodes: "df 3f 03 d5", fullText: "isb", functionName: "mmu_map_range", functionOffset: 0x3c, sourceFile: path, sourceLine: 23),
            DisassemblyInstruction(address: Address(0xffff800000102440), opcodes: "fd 7b c2 a8", fullText: "ldp x29, x30, [sp], #0x20", functionName: "mmu_map_range", functionOffset: 0x40, sourceFile: path, sourceLine: 24),
            DisassemblyInstruction(address: Address(0xffff800000102444), opcodes: "c0 03 5f d6", fullText: "ret", functionName: "mmu_map_range", functionOffset: 0x44, sourceFile: path, sourceLine: 24)
        ]

        let regs: [RegisterValue] = [
            RegisterValue(number: 0, name: "x0", rawHex: "0xffff800000208000", group: .general, annotation: "-> l3_table"),
            RegisterValue(number: 1, name: "x1", rawHex: "0x0000000040100000", group: .general, annotation: "phys_base"),
            RegisterValue(number: 2, name: "x2", rawHex: "0x0000000000000004", group: .general, annotation: "page_count = 4"),
            RegisterValue(number: 3, name: "x3", rawHex: "0x0000000000000000", group: .general, annotation: "idx"),
            RegisterValue(number: 4, name: "x4", rawHex: "0x0000000000000403", group: .general, annotation: "PTE flags"),
            RegisterValue(number: 5, name: "x5", rawHex: "0x0000000040100000", group: .general),
            RegisterValue(number: 6, name: "x6", rawHex: "0x0000000040100403", group: .general),
            RegisterValue(number: 29, name: "x29", rawHex: "0xffff8000001fffa0", group: .general, annotation: "FP"),
            RegisterValue(number: 30, name: "x30", rawHex: "0xffff800000101048", group: .general, annotation: "LR <kmain+0x48>"),
            RegisterValue(number: 31, name: "sp", rawHex: "0xffff8000001fff80", group: .general, annotation: "Kernel Stack"),
            RegisterValue(number: 32, name: "pc", rawHex: "0xffff800000102410", group: .general, annotation: "<mmu_map_range+0x10>"),
            RegisterValue(number: 33, name: "cpsr", rawHex: "0x00000000800003c5", group: .flags, annotation: "EL1h"),
            RegisterValue(number: 34, name: "sctlr_el1", rawHex: "0x0000000030d01805", group: .system, annotation: "MMU=1 C=1 I=1"),
            RegisterValue(number: 35, name: "ttbr0_el1", rawHex: "0x0000000040200000", group: .system, annotation: "User PGD"),
            RegisterValue(number: 36, name: "ttbr1_el1", rawHex: "0x0000000040204000", group: .system, annotation: "Kernel PGD"),
            RegisterValue(number: 37, name: "vbar_el1", rawHex: "0xffff800000100800", group: .system, annotation: "Vector Table"),
            RegisterValue(number: 38, name: "esr_el1", rawHex: "0x0000000000000000", group: .system, annotation: "EC=0x00"),
            RegisterValue(number: 39, name: "far_el1", rawHex: "0x0000000000000000", group: .system)
        ]

        let regions: [MemoryRegion] = [
            MemoryRegion(start: Address(0xffff800000100000), end: Address(0xffff800000120000), permissions: [.read, .execute], name: ".text (kernel.elf)", physicalBase: Address(0x40100000)),
            MemoryRegion(start: Address(0xffff800000120000), end: Address(0xffff800000140000), permissions: [.read], name: ".rodata (kernel.elf)", physicalBase: Address(0x40120000)),
            MemoryRegion(start: Address(0xffff8000001f0000), end: Address(0xffff800000200000), permissions: [.read, .write], name: "Kernel Stack (CPU 0)", physicalBase: Address(0x401f0000)),
            MemoryRegion(start: Address(0xffff800000208000), end: Address(0xffff800000210000), permissions: [.read, .write], name: "L3 Page Tables", physicalBase: Address(0x40208000)),
            MemoryRegion(start: Address(0xffff800009000000), end: Address(0xffff800009001000), permissions: [.read, .write], name: "PL011 UART MMIO", physicalBase: Address(0x09000000))
        ]

        return MockFixture(
            id: "aarch64-kernel-boot",
            title: "QEMU AArch64 Kernel (Mock)",
            architecture: .aarch64,
            sourcePath: path,
            sourceCode: src,
            instructions: insns,
            initialRegisters: regs,
            initialMemoryBase: Address(0xffff800000208000),
            initialStackPointer: Address(0xffff8000001fff80),
            regions: regions
        )
    }()

    public static let x86_64KernelPaging: MockFixture = {
        let path = "kernel/arch/x86_64/pf_handler.c"
        let src = """
        // x86-64 Higher-Half Kernel Page Fault Handler
        #include <stdint.h>
        #include "paging.h"

        int handle_page_fault(uint64_t fault_addr, uint64_t err_code) {
            if (fault_addr < KERNEL_BASE) {
                return -1;
            }
            uint64_t pte_idx = (fault_addr >> 12) & 0x1FF;
            if ((err_code & 0x1) == 0) {
                kernel_l1[pte_idx] = (fault_addr & ~0xFFFULL) | 0x3;
                return 0;
            }
            return -2;
        }
        """

        let insns: [DisassemblyInstruction] = [
            DisassemblyInstruction(address: Address(0xffffffff80104000), opcodes: "55", fullText: "push rbp", functionName: "handle_page_fault", functionOffset: 0x00, sourceFile: path, sourceLine: 5),
            DisassemblyInstruction(address: Address(0xffffffff80104001), opcodes: "48 89 e5", fullText: "mov rbp, rsp", functionName: "handle_page_fault", functionOffset: 0x01, sourceFile: path, sourceLine: 5),
            DisassemblyInstruction(address: Address(0xffffffff80104004), opcodes: "48 b8 00 00 00 80 ff ff", fullText: "movabs rax, 0xffffffff80000000", functionName: "handle_page_fault", functionOffset: 0x04, sourceFile: path, sourceLine: 6, comment: "KERNEL_BASE"),
            DisassemblyInstruction(address: Address(0xffffffff8010400e), opcodes: "48 39 c7", fullText: "cmp rdi, rax", functionName: "handle_page_fault", functionOffset: 0x0e, sourceFile: path, sourceLine: 6),
            DisassemblyInstruction(address: Address(0xffffffff80104011), opcodes: "72 24", fullText: "jb 0xffffffff80104037 <handle_page_fault+0x37>", functionName: "handle_page_fault", functionOffset: 0x11, sourceFile: path, sourceLine: 6),
            DisassemblyInstruction(address: Address(0xffffffff80104013), opcodes: "48 89 f8", fullText: "mov rax, rdi", functionName: "handle_page_fault", functionOffset: 0x13, sourceFile: path, sourceLine: 9),
            DisassemblyInstruction(address: Address(0xffffffff80104016), opcodes: "48 c1 e8 0c", fullText: "shr rax, 0xc", functionName: "handle_page_fault", functionOffset: 0x16, sourceFile: path, sourceLine: 9, comment: "fault_addr >> 12"),
            DisassemblyInstruction(address: Address(0xffffffff8010401a), opcodes: "25 ff 01 00 00", fullText: "and eax, 0x1ff", functionName: "handle_page_fault", functionOffset: 0x1a, sourceFile: path, sourceLine: 9, comment: "pte_idx"),
            DisassemblyInstruction(address: Address(0xffffffff8010401f), opcodes: "f6 c6 01", fullText: "test sil, 0x1", functionName: "handle_page_fault", functionOffset: 0x1f, sourceFile: path, sourceLine: 10, comment: "present bit?"),
            DisassemblyInstruction(address: Address(0xffffffff80104022), opcodes: "75 18", fullText: "jne 0xffffffff8010403c <handle_page_fault+0x3c>", functionName: "handle_page_fault", functionOffset: 0x22, sourceFile: path, sourceLine: 10),
            DisassemblyInstruction(address: Address(0xffffffff80104024), opcodes: "48 81 e7 00 f0 ff ff", fullText: "and rdi, -0x1000", functionName: "handle_page_fault", functionOffset: 0x24, sourceFile: path, sourceLine: 11),
            DisassemblyInstruction(address: Address(0xffffffff8010402b), opcodes: "48 83 cf 03", fullText: "or rdi, 0x3", functionName: "handle_page_fault", functionOffset: 0x2b, sourceFile: path, sourceLine: 11, comment: "PRESENT|RW"),
            DisassemblyInstruction(address: Address(0xffffffff8010402f), opcodes: "31 c0", fullText: "xor eax, eax", functionName: "handle_page_fault", functionOffset: 0x2f, sourceFile: path, sourceLine: 12),
            DisassemblyInstruction(address: Address(0xffffffff80104031), opcodes: "5d", fullText: "pop rbp", functionName: "handle_page_fault", functionOffset: 0x31, sourceFile: path, sourceLine: 15),
            DisassemblyInstruction(address: Address(0xffffffff80104032), opcodes: "c3", fullText: "ret", functionName: "handle_page_fault", functionOffset: 0x32, sourceFile: path, sourceLine: 15),
            DisassemblyInstruction(address: Address(0xffffffff80104037), opcodes: "b8 ff ff ff ff", fullText: "mov eax, 0xffffffff", functionName: "handle_page_fault", functionOffset: 0x37, sourceFile: path, sourceLine: 7),
            DisassemblyInstruction(address: Address(0xffffffff8010403c), opcodes: "5d", fullText: "pop rbp", functionName: "handle_page_fault", functionOffset: 0x3c, sourceFile: path, sourceLine: 14),
            DisassemblyInstruction(address: Address(0xffffffff8010403d), opcodes: "c3", fullText: "ret", functionName: "handle_page_fault", functionOffset: 0x3d, sourceFile: path, sourceLine: 14)
        ]

        let regs: [RegisterValue] = [
            RegisterValue(number: 0, name: "rax", rawHex: "0xffffffff80000000", group: .general, annotation: "KERNEL_BASE"),
            RegisterValue(number: 1, name: "rbx", rawHex: "0x0000000000000000", group: .general),
            RegisterValue(number: 2, name: "rcx", rawHex: "0x0000000000000001", group: .general),
            RegisterValue(number: 3, name: "rdx", rawHex: "0xffffffff80210000", group: .general, annotation: "-> kernel_l1"),
            RegisterValue(number: 4, name: "rsi", rawHex: "0x0000000000000002", group: .general, annotation: "err_code (Write, NP)"),
            RegisterValue(number: 5, name: "rdi", rawHex: "0xffffffff80345000", group: .general, annotation: "fault_addr"),
            RegisterValue(number: 6, name: "rbp", rawHex: "0xffffffff801fffa0", group: .general),
            RegisterValue(number: 7, name: "rsp", rawHex: "0xffffffff801fff80", group: .general),
            RegisterValue(number: 16, name: "rip", rawHex: "0xffffffff8010400e", group: .general, annotation: "<handle_page_fault+0xe>"),
            RegisterValue(number: 17, name: "eflags", rawHex: "0x0000000000000246", group: .flags, annotation: "IF PF ZF"),
            RegisterValue(number: 18, name: "cr0", rawHex: "0x0000000080050033", group: .system, annotation: "PG WP PE"),
            RegisterValue(number: 19, name: "cr2", rawHex: "0xffffffff80345000", group: .system, annotation: "Fault Linear Addr"),
            RegisterValue(number: 20, name: "cr3", rawHex: "0x000000000010b000", group: .system, annotation: "PML4 Phys Base"),
            RegisterValue(number: 21, name: "cr4", rawHex: "0x00000000000006f8", group: .system, annotation: "PAE PGE OSFXSR")
        ]

        let regions: [MemoryRegion] = [
            MemoryRegion(start: Address(0xffffffff80100000), end: Address(0xffffffff80120000), permissions: [.read, .execute], name: ".text (kernel64.elf)", physicalBase: Address(0x00100000)),
            MemoryRegion(start: Address(0xffffffff801f0000), end: Address(0xffffffff80200000), permissions: [.read, .write], name: "Kernel Stack (CPU 0)", physicalBase: Address(0x001f0000)),
            MemoryRegion(start: Address(0xffffffff80210000), end: Address(0xffffffff80218000), permissions: [.read, .write], name: "Kernel L1 Tables", physicalBase: Address(0x00210000))
        ]

        return MockFixture(
            id: "x86_64-kernel-paging",
            title: "QEMU x86-64 Kernel (Mock)",
            architecture: .x86_64,
            sourcePath: path,
            sourceCode: src,
            instructions: insns,
            initialRegisters: regs,
            initialMemoryBase: Address(0xffffffff80210000),
            initialStackPointer: Address(0xffffffff801fff80),
            regions: regions
        )
    }()
}

// MARK: - Symbol table

extension MockFixture {
    /// The fixture's symbol table: one function per distinct `functionName` in the listing
    /// (sized to its last instruction), plus the extra symbols the registers and regions refer to.
    public var symbols: [SymbolInfo] {
        let module = id.hasPrefix("x86_64") ? "kernel64.elf" : "kernel.elf"
        var order: [String] = []
        var byName: [String: [DisassemblyInstruction]] = [:]
        for insn in instructions {
            guard let name = insn.functionName else { continue }
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].append(insn)
        }
        let listed = order.compactMap { name -> SymbolInfo? in
            guard let insns = byName[name], let first = insns.min(by: { $0.address < $1.address }),
                  let last = insns.max(by: { $0.address < $1.address }) else { return nil }
            let lastLength = UInt64(last.opcodes.split(separator: " ").count)
            return SymbolInfo(
                name: name, kind: .function, address: first.address,
                size: last.address.rawValue - first.address.rawValue + max(lastLength, 1),
                section: ".text", module: module, file: sourcePath, line: first.sourceLine
            )
        }
        let extras = Self.extraSymbols(fixtureID: id).map {
            SymbolInfo(name: $0.name, kind: $0.kind, address: Address($0.address), size: $0.size,
                       isGlobal: $0.global, section: $0.section, module: module)
        }
        return (listed + extras).sorted { $0.address < $1.address }
    }

    private static func extraSymbols(fixtureID: String)
        -> [(name: String, kind: SymbolKind, address: UInt64, size: UInt64, global: Bool, section: String)] {
        if fixtureID.hasPrefix("x86_64") {
            return [
                ("_start", .function, 0xffffffff80100000, 0x40, true, ".text"),
                ("kmain", .function, 0xffffffff80101000, 0x120, true, ".text"),
                ("isr_page_fault", .function, 0xffffffff80103f00, 0x30, false, ".text"),
                ("boot_stack", .variable, 0xffffffff801f0000, 0x10000, false, ".bss"),
                ("kernel_l1", .variable, 0xffffffff80210000, 0x1000, true, ".bss"),
            ]
        }
        return [
            ("_start", .function, 0xffff800000100000, 0x80, true, ".text"),
            ("vectors", .function, 0xffff800000100800, 0x800, true, ".text"),
            ("kmain", .function, 0xffff800000101000, 0x100, true, ".text"),
            ("uart_putc", .function, 0xffff800000101200, 0x2c, false, ".text"),
            ("banner", .variable, 0xffff800000120000, 0x40, false, ".rodata"),
            ("boot_stack", .variable, 0xffff8000001f0000, 0x10000, false, ".bss"),
            ("l3_table", .variable, 0xffff800000208000, 0x1000, true, ".bss"),
        ]
    }
}
