// A C program for exercising Archer under LLDB: locals of many shapes, a deep call
// stack, a loop whose values change on every step, a heap buffer for the hex view,
// worker threads, and output on stdout and stderr for the Console.
//
// Good places to stop: fib (recursion), checksum (loop), worker (threads).

#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef enum { SHAPE_CIRCLE, SHAPE_RECT, SHAPE_TRIANGLE } ShapeKind;

typedef struct {
    double x, y;
} Point;

typedef struct {
    ShapeKind kind;
    Point origin;
    union {
        double radius;
        struct { double width, height; } size;
        Point corners[3];
    } u;
    const char *name;
} Shape;

typedef struct Node {
    int value;
    struct Node *next;
} Node;

typedef struct {
    int id;
    int iterations;
    volatile uint64_t total;
} WorkerArgs;

static int global_counter = 0;
static const char banner[] = "Archer C showcase";

static int fib(int n) {
    if (n < 2) {
        return n;
    }
    int a = fib(n - 1);
    int b = fib(n - 2);
    return a + b;
}

static uint32_t checksum(const uint8_t *bytes, size_t length) {
    uint32_t sum = 0;
    for (size_t i = 0; i < length; i++) {
        sum = (sum << 5) - sum + bytes[i];
        global_counter++;
    }
    return sum;
}

static Node *make_list(int count) {
    Node *head = NULL;
    for (int i = count; i > 0; i--) {
        Node *node = malloc(sizeof *node);
        node->value = i * i;
        node->next = head;
        head = node;
    }
    return head;
}

static void free_list(Node *head) {
    while (head) {
        Node *next = head->next;
        free(head);
        head = next;
    }
}

static double area(const Shape *shape) {
    switch (shape->kind) {
    case SHAPE_CIRCLE:
        return 3.14159265358979 * shape->u.radius * shape->u.radius;
    case SHAPE_RECT:
        return shape->u.size.width * shape->u.size.height;
    case SHAPE_TRIANGLE: {
        const Point *p = shape->u.corners;
        double twice = (p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y);
        return twice < 0 ? -twice / 2 : twice / 2;
    }
    }
    return 0;
}

static void *worker(void *raw) {
    WorkerArgs *args = raw;
    for (int i = 0; i < args->iterations; i++) {
        args->total += (uint64_t)fib(15 + args->id) * (uint64_t)(i + 1);
        usleep(1000);
    }
    printf("worker %d done: total=%llu\n", args->id, (unsigned long long)args->total);
    return NULL;
}

int main(int argc, char **argv) {
    printf("%s, pid %d, %d argument(s)\n", banner, getpid(), argc - 1);
    for (int i = 1; i < argc; i++) {
        printf("  argv[%d] = %s\n", i, argv[i]);
    }

    int numbers[8] = {3, 1, 4, 1, 5, 9, 2, 6};
    char message[32];
    strncpy(message, "hello, debugger", sizeof message);
    Shape shapes[3] = {
        {.kind = SHAPE_CIRCLE, .origin = {0, 0}, .u.radius = 2.5, .name = "circle"},
        {.kind = SHAPE_RECT, .origin = {1, 1}, .u.size = {3, 4}, .name = "rect"},
        {.kind = SHAPE_TRIANGLE, .origin = {0, 0}, .u.corners = {{0, 0}, {4, 0}, {0, 3}}, .name = "triangle"},
    };

    for (int i = 0; i < 3; i++) {
        double a = area(&shapes[i]);
        printf("%-8s area %.2f\n", shapes[i].name, a);
    }

    int f = fib(10);
    printf("fib(10) = %d\n", f);

    // A recognizable pattern for the hex view: 0x00..0xff, then the message.
    size_t buffer_size = 256 + sizeof message;
    uint8_t *buffer = malloc(buffer_size);
    for (int i = 0; i < 256; i++) {
        buffer[i] = (uint8_t)i;
    }
    memcpy(buffer + 256, message, sizeof message);
    uint32_t sum = checksum(buffer, buffer_size);
    printf("checksum = 0x%08x over %zu bytes at %p\n", sum, buffer_size, (void *)buffer);

    Node *list = make_list(6);
    int list_sum = 0;
    for (Node *node = list; node; node = node->next) {
        list_sum += node->value;
    }
    printf("list sum = %d\n", list_sum);

    pthread_t threads[3];
    WorkerArgs args[3];
    for (int i = 0; i < 3; i++) {
        args[i] = (WorkerArgs){.id = i, .iterations = 20 + i * 10, .total = 0};
        pthread_create(&threads[i], NULL, worker, &args[i]);
    }
    for (int i = 0; i < 3; i++) {
        pthread_join(threads[i], NULL);
    }

    fprintf(stderr, "this line goes to stderr\n");
    int sorted_first = numbers[0];
    free_list(list);
    free(buffer);
    printf("done (counter=%d, first=%d)\n", global_counter, sorted_first);
    return 0;
}
