#include <poll.h>
#include <unistd.h>

// Only the single-use helper blocks here. Watch Chrome's pipe during the
// choice too. EOF, an error, or more input must withdraw the pending choice.
int demoRead(int fd, void *buffer, int capacity, int timeout) {
    struct pollfd inputs[] = {
        {.fd = fd, .events = POLLIN},
        {.fd = STDIN_FILENO, .events = POLLIN},
    };
    if (timeout <= 0 || poll(inputs, fd == STDIN_FILENO ? 1 : 2, timeout) <= 0 ||
        inputs[1].revents || !(inputs[0].revents & POLLIN)) {
        return -1;
    }
    return (int)read(fd, buffer, capacity);
}

int demoWrite(int fd, const void *buffer, int length) {
    return (int)write(fd, buffer, length);
}
