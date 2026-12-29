// Only a supported browser launches this helper. It passes a message to AuthPass and
// one answer back. Linked statically, so that nothing can be preloaded.
//
// Other programs of the same user can still get around the checks, for example
// by loading their own code into Chrome. See the README.
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <spawn.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include "identity.h"

namespace {
// The same as Frame.limit in the app. Passkeys need more than logins.
constexpr size_t kMax = 16 * 1024 + 4;

// The program of a running process, empty if it belongs to another user, has
// ended or was replaced.
std::string program(pid_t pid) {
  char path[4096];
  const auto link = "/proc/" + std::to_string(pid) + "/exe";
  const ssize_t length = readlink(link.c_str(), path, sizeof(path));
  if (length <= 0 || length >= static_cast<ssize_t>(sizeof(path))) return {};
  return std::string(path, static_cast<size_t>(length));
}

std::string directory() {
  const auto path = program(getpid());
  return path.empty() ? path : path.substr(0, path.rfind('/'));
}

// The same as in security.dart. Only for finding AuthPass, which is checked
// below.
std::string socketPath(const std::string& folder) {
  const char* runtime = getenv("XDG_RUNTIME_DIR");
  struct stat info {};
  if (!runtime || runtime[0] != '/' || stat(runtime, &info) != 0 ||
      !S_ISDIR(info.st_mode) || info.st_uid != getuid() || (info.st_mode & 077)) {
    return {};
  }
  uint64_t hash = 0xcbf29ce484222325;
  for (const char c : folder) {
    hash = (hash ^ static_cast<unsigned char>(c)) * 0x100000001b3;
  }
  char id[17];
  snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(hash));
  return std::string(runtime) + "/authpass-chrome-" + id;
}

// Whether this copy of AuthPass runs already, also if it isn't ready yet or was
// replaced by an update.
bool running(const std::string& app) {
  DIR* processes = opendir("/proc");
  if (!processes) return true;
  bool found = false;
  while (const dirent* entry = found ? nullptr : readdir(processes)) {
    const pid_t pid = atoi(entry->d_name);
    if (pid <= 0) continue;
    const auto path = program(pid);
    found = path == app || path == app + " (deleted)";
  }
  closedir(processes);
  return found;
}

// Starts AuthPass on its own, so that it stays when Chrome ends this program.
bool startApp(const std::string& folder, const std::string& socket) {
  const auto app = folder + "/authpass";
  // Two clicks must not start two copies. The lock ends with this program, when
  // the first copy is already there to be found.
  const int lock = open((socket + ".start").c_str(),
                        O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
  if (lock < 0) return false;
  for (int i = 0; flock(lock, LOCK_EX | LOCK_NB) != 0; i++) {
    if (i == 50) return false;
    usleep(100000);
  }
  if (running(app)) return true;
  // Chrome's start script puts its own folders there.
  unsetenv("LD_LIBRARY_PATH");
  const char* home = getenv("HOME");
  if (home && chdir(home) != 0) return false;

  posix_spawnattr_t attributes;
  posix_spawn_file_actions_t files;
  if (posix_spawnattr_init(&attributes) != 0 ||
      posix_spawn_file_actions_init(&files) != 0) {
    return false;
  }
  sigset_t pipe;
  sigemptyset(&pipe);
  sigaddset(&pipe, SIGPIPE);
  std::string name = app;
  char* arguments[] = {name.data(), nullptr};
  pid_t pid;
  // Chrome waits as long as anybody has the pipe for the answer.
  return posix_spawnattr_setsigdefault(&attributes, &pipe) == 0 &&
      posix_spawnattr_setflags(
          &attributes, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF) == 0 &&
      posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDWR, 0) == 0 &&
      posix_spawn_file_actions_adddup2(&files, 0, 1) == 0 &&
      posix_spawn_file_actions_adddup2(&files, 0, 2) == 0 &&
      posix_spawn(&pid, app.c_str(), &files, &attributes, arguments, environ) == 0;
}

// After an update, Linux calls the browser that still runs deleted. Only the
// administrator can create a file with such a name in its folder.
bool startedByBrowser() {
  const auto parent = program(getppid());
#ifdef AUTHPASS_FIREFOX
  // The supported Mozilla installation and its ancestors must be owned
  // by root. Reject renamed, replaced and user-writable binaries.
  if (parent != "/opt/firefox/firefox" && parent != "/opt/firefox/firefox-bin") return false;
  for (const char* path : {"/opt", "/opt/firefox", parent.c_str()}) {
    struct stat info {};
    if (lstat(path, &info) != 0 || info.st_uid != 0 || (info.st_mode & 022) ||
        S_ISLNK(info.st_mode)) return false;
  }
  return true;
#else
  // Match DesktopBrowser.linuxExecutable. No user-writable installations.
  for (const char* path : {kChrome, "/opt/microsoft/msedge/msedge",
                           "/opt/brave.com/brave/brave"}) {
    if (parent == path || parent == std::string(path) + " (deleted)") return true;
  }
  return false;
#endif
}

// Chrome sends nothing more while it waits. More input or a closed port both
// withdraw the request.
bool silent(int fd) {
  pollfd state{fd, POLLIN | POLLRDHUP, 0};
  return poll(&state, 1, 0) == 0;
}

// One message with its length in front. Returns 0 for anything else.
size_t readFrame(int from, unsigned char* bytes, int timeout, int watch = -1) {
  using Clock = std::chrono::steady_clock;
  const auto deadline = Clock::now() + std::chrono::milliseconds(timeout);
  size_t used = 0;
  while (true) {
    const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(
        deadline - Clock::now()).count();
    if (left <= 0) return 0;
    pollfd states[2] = {{from, POLLIN, 0}, {watch, POLLIN | POLLRDHUP, 0}};
    const int ready = poll(states, 2, static_cast<int>(left));
    if (ready < 0 && errno == EINTR) continue;
    if (ready <= 0 || states[1].revents) return 0;
    const ssize_t count = read(from, bytes + used, kMax - used);
    if (count <= 0) return 0;
    used += static_cast<size_t>(count);
    if (used < 4) continue;
    uint32_t length;
    memcpy(&length, bytes, 4);
    if (!length || length > kMax - 4 || used > length + 4) return 0;
    if (used == length + 4) return used;
  }
}

// The extension asks for this after a click, if nobody answers. AuthPass never
// gets this message.
constexpr char kStart[] = "{\"start\":true}";
constexpr char kStarted[] = "{\"started\":true}";

bool isStart(const unsigned char* frame, size_t size) {
  return size == 4 + sizeof(kStart) - 1 &&
      memcmp(frame + 4, kStart, sizeof(kStart) - 1) == 0;
}

bool writeAll(int to, const unsigned char* bytes, size_t size) {
  while (size) {
    const ssize_t count = write(to, bytes, size);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) return false;
    bytes += count;
    size -= static_cast<size_t>(count);
  }
  return true;
}
}  // namespace

int main(int argc, char** argv) {
#ifdef AUTHPASS_FIREFOX
  const char* home = getenv("HOME");
  if (argc != 3 || !home || *home != '/' ||
      std::string(home) + "/.mozilla/native-messaging-hosts/app.authpass.demo.json" != argv[1] ||
      strcmp(argv[2], "autofill@authpass.app") != 0) return 64;
#else
  if (argc != 2 || strcmp(argv[1], kOrigin) != 0) return 64;
#endif
  if (!startedByBrowser()) return 77;
  signal(SIGPIPE, SIG_IGN);
  unsigned char frame[kMax];
  const size_t request = readFrame(STDIN_FILENO, frame, 3000);
  if (!request) return 1;

  const auto folder = directory();
  const auto path = folder.empty() ? folder : socketPath(folder);
  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  if (path.empty() || path.size() >= sizeof(address.sun_path)) return 1;
  if (isStart(frame, request)) {
    if (!startedByBrowser() || !silent(STDIN_FILENO) || !startApp(folder, path)) return 1;
    const uint32_t length = sizeof(kStarted) - 1;
    memcpy(frame, &length, 4);
    memcpy(frame + 4, kStarted, length);
    return writeAll(STDOUT_FILENO, frame, 4 + length) ? 0 : 1;
  }
  memcpy(address.sun_path, path.c_str(), path.size() + 1);
  const int app = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (app < 0 || connect(app, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0) {
    return 1;
  }
  ucred server{};
  socklen_t size = sizeof(server);
  if (getsockopt(app, SOL_SOCKET, SO_PEERCRED, &server, &size) != 0 ||
      server.uid != getuid() || program(server.pid) != folder + "/authpass" ||
      !startedByBrowser() || !silent(STDIN_FILENO) || !writeAll(app, frame, request)) {
    return 1;
  }
  // AuthPass has its own limits. Saving a passkey can take minutes, and its
  // website has to get the answer.
  const size_t reply = readFrame(app, frame, 905000, STDIN_FILENO);
  return reply && silent(STDIN_FILENO) && startedByBrowser() &&
      writeAll(STDOUT_FILENO, frame, reply) ? 0 : 1;
}
