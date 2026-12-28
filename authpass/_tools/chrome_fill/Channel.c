// The Mac launcher passes one message from Chrome to AuthPass and one answer
// back. The same as linux/host.cpp, with the checks of Bridge.m and Peer.m.
//
// This is C, because a Dart program needs dartaotruntime. Apple rejects apps
// which contain it for the private function _dyld_find_unwind_sections.
#include "Channel.h"

#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int64_t now(void) {
    return (int64_t)(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1000000);
}

size_t readFrame(int from, uint8_t *bytes, int timeout, int watch) {
    const int64_t deadline = now() + timeout;
    size_t used = 0;
    while (1) {
        const int64_t left = deadline - now();
        if (left <= 0) return 0;
        struct pollfd states[] = {
            {.fd = from, .events = POLLIN},
            {.fd = watch, .events = POLLIN},
        };
        const int ready = poll(states, watch < 0 ? 1 : 2, (int)left);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0 || states[1].revents || !(states[0].revents & POLLIN)) return 0;
        const ssize_t count = read(from, bytes + used, kFrameMax - used);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return 0;
        used += (size_t)count;
        if (used < 4) continue;
        uint32_t length;
        memcpy(&length, bytes, 4);
        if (!length || length > kFrameLimit || used > length + 4) return 0;
        if (used == length + 4) return used;
    }
}

bool writeAll(int to, const uint8_t *bytes, size_t size) {
    while (size) {
        const ssize_t count = write(to, bytes, size);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return false;
        bytes += count;
        size -= (size_t)count;
    }
    return true;
}

// The extension asks for this after a click, if nobody answers. AuthPass never
// gets this message.
static const char kStart[] = "{\"start\":true}";
static const char kStarted[] = "{\"started\":true}";

bool relay(int app, bool (*start)(void)) {
    signal(SIGPIPE, SIG_IGN);
    uint8_t frame[kFrameMax];
    const size_t request = readFrame(STDIN_FILENO, frame, 3000, -1);
    if (request == 4 + sizeof(kStart) - 1 && !memcmp(frame + 4, kStart, sizeof(kStart) - 1)) {
        if (app < 0 && !start()) return false;
        const uint32_t length = sizeof(kStarted) - 1;
        memcpy(frame, &length, 4);
        memcpy(frame + 4, kStarted, length);
        return writeAll(STDOUT_FILENO, frame, 4 + length);
    }
    if (app < 0 || !request || !writeAll(app, frame, request)) return false;
    // Slightly longer than AuthPass and the extension wait for a choice.
    // Closing the port or sending more withdraws the request.
    const size_t reply = readFrame(app, frame, 305000, STDIN_FILENO);
    return reply && writeAll(STDOUT_FILENO, frame, reply);
}
