#import <Foundation/Foundation.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

extern const char *s1Socket(void);
extern bool s1CheckRunner(int fd);
#ifndef S1_PING_ONLY
extern bool s1CheckChrome(pid_t parent);
#endif

// Keep the signed launcher alive until the Runner has identified it. The
// snapshot inherits this exact socket and cannot reconnect as a launcher.
static int openChannel(void) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    const char *path = s1Socket();
    if (!path) return -1;
    size_t length = strlcpy(address.sun_path, path, sizeof(address.sun_path));
    free((void *)path);
    if (length >= sizeof(address.sun_path)) return -1;
    address.sun_len = SUN_LEN(&address);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    struct timeval deadline = {.tv_sec = 2};
    int yes = 1;
    uint8_t ack;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes)) ||
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &deadline, sizeof(deadline)) ||
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &deadline, sizeof(deadline)) ||
        connect(fd, (struct sockaddr *)&address, address.sun_len) ||
        read(fd, &ack, 1) != 1 || ack != 0 || !s1CheckRunner(fd)) {
        close(fd);
        return -1;
    }
    return fd;
}

// Chrome supplies the origin, but the runtime needs the snapshot path first.
// Replace this process so Chrome retains its pipes, PID and termination control.
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2 || strcmp(argv[1], S1_ORIGIN)) {
            return 64;
        }
        // Chrome executes the binary directly, bypassing Launch Services.
        if (![NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:
                (NSOperatingSystemVersion){15, 0, 0}]) {
            fputs("S1 requires macOS 15 or later\n", stderr);
            return 78;
        }
#ifndef S1_PING_ONLY
        pid_t parent = getppid();
        if (!s1CheckChrome(parent)) return 77;
#endif
        int fd = openChannel();
#ifndef S1_PING_ONLY
        // The socket handshake can block. Require the same live Chrome
        // parent before handing either pipe to the chooser runtime.
        if (fd < 3 || !s1CheckChrome(parent)) return 77;
#endif
        NSBundle *bundle = NSBundle.mainBundle;
        NSURL *runtime = [bundle.executableURL.URLByDeletingLastPathComponent
            URLByAppendingPathComponent:@"dartaotruntime"];
        NSURL *snapshot = [bundle.privateFrameworksURL
            URLByAppendingPathComponent:@"bridge.dylib"];
        char descriptor[16];
        snprintf(descriptor, sizeof(descriptor), "%d", fd);
        execl(runtime.fileSystemRepresentation, runtime.fileSystemRepresentation,
              snapshot.fileSystemRepresentation, argv[1], descriptor, (char *)NULL);
        perror("S1 exec dartaotruntime");
        return 70;
    }
}
