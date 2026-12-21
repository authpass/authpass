#import <Foundation/Foundation.h>
#include <unistd.h>

// Chrome supplies the origin, but the runtime needs the snapshot path first.
// Replace this process so Chrome retains its pipes, PID and termination control.
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) return 64;
        // Chrome executes the binary directly, bypassing Launch Services.
        if (![NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:
                (NSOperatingSystemVersion){15, 0, 0}]) {
            fputs("S1 requires macOS 15 or later\n", stderr);
            return 78;
        }
        NSBundle *bundle = NSBundle.mainBundle;
        NSURL *runtime = [bundle.executableURL.URLByDeletingLastPathComponent
            URLByAppendingPathComponent:@"dartaotruntime"];
        NSURL *snapshot = [bundle.privateFrameworksURL
            URLByAppendingPathComponent:@"bridge.dylib"];
        execl(runtime.fileSystemRepresentation, runtime.fileSystemRepresentation,
              snapshot.fileSystemRepresentation, argv[1], (char *)NULL);
        perror("S1 exec dartaotruntime");
        return 70;
    }
}
