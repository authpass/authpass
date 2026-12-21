#import <Foundation/Foundation.h>

// Called by both Dart AOT processes. Never infer the path from HOME.
const char *s1Socket(void) {
    @autoreleasepool {
        NSURL *url = [NSFileManager.defaultManager
            containerURLForSecurityApplicationGroupIdentifier:@"64ZPC769JY.authpass.s1"];
        if (!url) return NULL;
        return strdup([url URLByAppendingPathComponent:@"ping.sock"].fileSystemRepresentation);
    }
}
