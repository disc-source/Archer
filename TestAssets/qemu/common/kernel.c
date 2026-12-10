// A tiny freestanding kernel for exercising Archer's GDB/MI3 backend against QEMU's
// GDB stub. The same code is built for aarch64 and x86_64; each arch supplies boot.S
// and arch.c (serial output and a cycle counter).
//
// It never returns: after a short setup it runs a round-robin "scheduler" over a
// task table forever, so Pause always lands somewhere with live state.
//
// Good places to stop: kernel_main, schedule, task_tick, checksum, factorial.

#include "arch.h"

#define TASK_COUNT 4
#define RING_SIZE 16

typedef enum { TASK_READY, TASK_RUNNING, TASK_SLEEPING, TASK_DONE } TaskState;

typedef struct {
    u32 id;
    TaskState state;
    const char *name;
    u64 runtime;
    u64 wake_at;
    u32 priority;
    u8 stack[64];
} Task;

typedef struct {
    u32 head, tail;
    u64 items[RING_SIZE];
} Ring;

// Globals land in .data / .bss: watch them in the memory and hex views.
volatile u64 ticks;
u32 scheduler_rounds;
Task tasks[TASK_COUNT];
Ring events;
const char greeting[] = "archer test kernel";
u8 pattern[256];

static void kputs(const char *s) {
    while (*s) {
        if (*s == '\n') arch_putc('\r');
        arch_putc(*s++);
    }
}

// The compiler may emit calls to these for struct copies and zeroing.
void *memset(void *dst, int value, unsigned long n) {
    u8 *d = dst;
    while (n--) *d++ = (u8)value;
    return dst;
}

void *memcpy(void *dst, const void *src, unsigned long n) {
    u8 *d = dst;
    const u8 *s = src;
    while (n--) *d++ = *s++;
    return dst;
}

static void put_hex(u64 value, int digits) {
    static const char hex[] = "0123456789abcdef";
    for (int shift = (digits - 1) * 4; shift >= 0; shift -= 4) {
        arch_putc(hex[(value >> shift) & 0xf]);
    }
}

static void put_dec(u64 value) {
    char buf[21];
    int i = 0;
    do {
        buf[i++] = (char)('0' + value % 10);
        value /= 10;
    } while (value);
    while (i--) arch_putc(buf[i]);
}

static u64 factorial(u32 n) {
    if (n <= 1) return 1;
    return n * factorial(n - 1);
}

static u32 checksum(const u8 *bytes, u32 length) {
    u32 sum = 0;
    for (u32 i = 0; i < length; i++) {
        sum = (sum << 5) - sum + bytes[i];
    }
    return sum;
}

static void ring_push(Ring *ring, u64 value) {
    ring->items[ring->head % RING_SIZE] = value;
    ring->head++;
    if (ring->head - ring->tail > RING_SIZE) ring->tail++;
}

static void task_init(Task *task, u32 id, const char *name, u32 priority) {
    task->id = id;
    task->name = name;
    task->state = TASK_READY;
    task->priority = priority;
    task->runtime = 0;
    task->wake_at = 0;
    for (u32 i = 0; i < sizeof task->stack; i++) {
        task->stack[i] = (u8)(0xA0 + id);
    }
}

static void task_tick(Task *task) {
    task->state = TASK_RUNNING;
    u64 work = factorial(5 + task->id) % 1000;
    task->runtime += work;
    ring_push(&events, ((u64)task->id << 32) | (u32)work);

    if (task->runtime % 7 == 0) {
        task->state = TASK_SLEEPING;
        task->wake_at = ticks + task->priority * 3;
    } else {
        task->state = TASK_READY;
    }
}

static Task *schedule(void) {
    Task *best = 0;
    for (u32 i = 0; i < TASK_COUNT; i++) {
        Task *task = &tasks[i];
        if (task->state == TASK_SLEEPING && ticks >= task->wake_at) {
            task->state = TASK_READY;
        }
        if (task->state != TASK_READY) continue;
        if (!best || task->runtime / task->priority < best->runtime / best->priority) {
            best = task;
        }
    }
    scheduler_rounds++;
    return best;
}

static void delay(u32 iterations) {
    for (volatile u32 i = 0; i < iterations; i++) {
    }
}

void kernel_main(void) {
    kputs("\n");
    kputs(greeting);
    kputs(" on " ARCH_NAME "\n");

    for (u32 i = 0; i < sizeof pattern; i++) {
        pattern[i] = (u8)i;
    }
    u32 sum = checksum(pattern, sizeof pattern);
    kputs("pattern checksum 0x");
    put_hex(sum, 8);
    kputs(" at 0x");
    put_hex((u64)(uintptr)pattern, 16);
    kputs("\n");

    task_init(&tasks[0], 0, "idle", 8);
    task_init(&tasks[1], 1, "net", 2);
    task_init(&tasks[2], 2, "disk", 3);
    task_init(&tasks[3], 3, "shell", 1);

    u64 start = arch_cycles();
    for (;;) {
        ticks++;
        Task *next = schedule();
        if (next) task_tick(next);

        if (ticks % 200000 == 0) {
            kputs("tick ");
            put_dec(ticks);
            kputs(" rounds ");
            put_dec(scheduler_rounds);
            kputs(" cycles 0x");
            put_hex(arch_cycles() - start, 16);
            kputs("\n");
        }
        delay(50);
    }
}
