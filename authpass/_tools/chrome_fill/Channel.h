#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// The same as Frame.limit in the app, which chrome_frame_test.dart checks. The
// length in front has four more bytes.
enum { kFrameLimit = 16384, kFrameMax = 4 + kFrameLimit };

// One message with its length in front. Returns 0 for anything else, after the
// timeout in milliseconds, or if anything happens on watch (-1 for nothing).
size_t readFrame(int from, uint8_t *bytes, int timeout, int watch);
bool writeAll(int to, const uint8_t *bytes, size_t size);

// Passes on one request from Chrome and its answer. The app is negative if it
// doesn't answer. Then only the request to start it does something.
bool relay(int app, bool (*start)(void));
