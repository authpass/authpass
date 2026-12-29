// The disposable test host checks Firefox with the launcher's real rule.
// It never connects to a Runner. The fixture accepts only synthetic messages.
#import <Foundation/Foundation.h>
#include <unistd.h>

extern bool s1CheckBrowser(pid_t parent, bool firefox);

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3 || strcmp(argv[2], "autofill@authpass.app")) return 64;
        pid_t parent = getppid();
        if (!s1CheckBrowser(parent, true)) return 77;
        NSString *folder = [@(argv[0]) stringByDeletingLastPathComponent];
        NSString *fixture = [folder stringByAppendingPathComponent:@"fixture.mjs"];
        execl(TEST_NODE, TEST_NODE, fixture.fileSystemRepresentation, argv[1], argv[2], NULL);
        return 1;
    }
}
