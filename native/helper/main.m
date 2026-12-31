// FileIndexHelper: reads the disk into the index and ends, and its memory goes with it
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <sys/resource.h>
#include <unistd.h>
#import "../index.h"

// Says ten times a second how many it has seen, four bytes each time.
static void *say(void *x) {
    for (uint32_t n;; usleep(100000)) {
        n = index_seen();
        if (write(1, &n, sizeof n) < 0) return 0;
    }
}

// FileIndexHelper out hidden roots ignores
int main(int argc, char **argv) {
    if (argc != 5) return 2;
    setpriority(PRIO_PROCESS, 0, 5);
    @autoreleasepool {
        rules_t p = index_rules(argv[3], argv[4], atoi(argv[2]));
        pthread_t t;
        pthread_create(&t, 0, say, 0);
        return index_make(&p, argv[1]);
    }
}
