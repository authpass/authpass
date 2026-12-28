#import <Foundation/Foundation.h>

// Called by the launcher and the Runner. Never infer the path from HOME.
const char *s1Socket(void) {
    @autoreleasepool {
        NSURL *url = [NSFileManager.defaultManager
            containerURLForSecurityApplicationGroupIdentifier:@S1_GROUP];
        if (!url) return NULL;
        return strdup([url URLByAppendingPathComponent:@"ping.sock"].fileSystemRepresentation);
    }
}
