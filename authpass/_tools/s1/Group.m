#import <Foundation/Foundation.h>
#include <unistd.h>

// Called by the launcher and the Runner. Never infer the path from HOME.
const char *s1Socket(void) {
    @autoreleasepool {
        NSURL *url = [NSFileManager.defaultManager
            containerURLForSecurityApplicationGroupIdentifier:@S1_GROUP];
        if (!url) return NULL;
        return strdup([url URLByAppendingPathComponent:@"ping.sock"].fileSystemRepresentation);
    }
}

// The launcher set a two-second socket timeout before exec. The single-use
// AOT process owns this descriptor until it replies to Chrome and exits.
int s1Ping(int fd) {
    uint8_t byte = 1;
    if (fd < 3 || write(fd, &byte, 1) != 1 || read(fd, &byte, 1) != 1) return -1;
    return byte;
}
