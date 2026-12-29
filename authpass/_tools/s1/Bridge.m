#import <AppKit/AppKit.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <pwd.h>

#include "../chrome_fill/Channel.h"

extern const char *s1Socket(void);
extern bool s1CheckRunner(int fd);
#ifndef S1_PING_ONLY
extern bool s1CheckBrowser(pid_t parent, bool firefox);
#endif

#ifdef S1_FIREFOX_PREVIEW
// Firefox supplies the full manifest path and the add-on ID. These arguments
// select which signed parent to require. They don't authenticate the caller.
static bool firefoxArguments(int argc, char **argv) {
    if (argc != 3 || strcmp(argv[2], "autofill@authpass.app")) return false;
    struct passwd *user = getpwuid(getuid());
    if (!user || !user->pw_dir) return false;
    NSString *expected = [@(user->pw_dir) stringByAppendingPathComponent:
        @"Library/Application Support/Mozilla/NativeMessagingHosts/app.authpass.demo.json"];
    return expected && !strcmp(argv[1], expected.fileSystemRepresentation);
}
#endif

// Both sides check each other on this socket. Never reopen it or retry a
// lost request.
static int openChannel(bool firefox) {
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
        read(fd, &ack, 1) != 1 || ack != (firefox ? 1 : 0) || !s1CheckRunner(fd)) {
        close(fd);
        return -1;
    }
    return fd;
}

#ifndef S1_PING_ONLY
// Starts the AuthPass around this launcher. If it runs already, that only brings
// it to the front. Chrome's connection isn't inherited, as the system starts it.
static bool startApp(void) {
    NSURL *app = NSBundle.mainBundle.bundleURL;
    for (int i = 0; i < 3; i++) app = app.URLByDeletingLastPathComponent;
    if (![app.pathExtension isEqualToString:@"app"]) return false;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block bool started = false;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:app
                                        configuration:NSWorkspaceOpenConfiguration.configuration
                                    completionHandler:^(NSRunningApplication *running, NSError *error) {
        started = running && !error;
        dispatch_semaphore_signal(done);
    }];
    return !dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) && started;
}
#endif

#ifdef S1_PING_ONLY
// The fixture accepts only the exact JSON string "ping".
static int ping(int fd) {
    static const char expected[] = "\6\0\0\0\"ping\"";
    uint8_t bytes[kFrameMax];
    const char *result = "invalid";
    if (readFrame(STDIN_FILENO, bytes, 2000, -1) == sizeof(expected) - 1 &&
        !memcmp(bytes, expected, sizeof(expected) - 1)) {
        uint8_t byte = 1;
        const bool answered = fd >= 3 && write(fd, &byte, 1) == 1 &&
            read(fd, &byte, 1) == 1 && byte == 2;
        result = answered ? "pong" : "unavailable";
    }
    const uint32_t length = (uint32_t)snprintf(
        (char *)bytes + 4, sizeof(bytes) - 4, "\"%s\"", result);
    memcpy(bytes, &length, 4);
    return writeAll(STDOUT_FILENO, bytes, length + 4) ? 0 : 1;
}
#endif

int main(int argc, char **argv) {
    @autoreleasepool {
        bool firefox = false;
#ifdef S1_FIREFOX_PREVIEW
        firefox = firefoxArguments(argc, argv);
#endif
        if (!firefox && (argc < 2 || strcmp(argv[1], S1_ORIGIN))) {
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
        if (!s1CheckBrowser(parent, firefox)) return 77;
#endif
        int fd = openChannel(firefox);
#ifndef S1_PING_ONLY
        // The socket handshake can block. Require the same live browser
        // parent before reading its request.
        if (!s1CheckBrowser(parent, firefox)) return 77;
        return relay(fd < 3 ? -1 : fd, startApp) ? 0 : 1;
#else
        return ping(fd);
#endif
    }
}
