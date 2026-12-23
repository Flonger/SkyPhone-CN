// Offline fixtures for test-local-loop.py. No network headers or real sockets.
// Use host byte order consistently for simulated kernel addresses and ports.
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define REQUIRE(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "case %d, line %d: %s\n", scenario, __LINE__, #condition); \
        exit(1); \
    } \
} while (0)

enum {
    success, wrongInterface, down, peerIsLocal, socketFailed, noRoute,
    unexpectedSource, unexpectedPort, proxyAckOnly, refused, unscoped,
    interrupted, interfaceError, wildcard, lowPort, clockError, routeLost,
    immediate, delayed, acceptFailed, timeout, ambiguous, repeatedInterrupt,
    missingIndex, noLocalAddress, portConflict, listenerFirst, scenarioCount
};

enum { udpFD = 1, serverFD, clientFD, acceptedFD, serverPort = 57345, clientPort = 59311 };
static const uint32_t target = 0x0a070001u;
static uint32_t address;
static int scenario, allocated, handles, routed, pollCount, clockMs, dialed;
static int pinned[4], noSignal[4], nonblocking[4];

// Keep names private even on platforms with implicit system declarations.
#define clock_gettime fakeClock
#define timespec fakeTime
#define socket fakeSocket
#define connect fakeConnect
#define close fakeClose
#define getsockname fakeSockname
#define getifaddrs fakeInterfaces
#define freeifaddrs fakeFreeInterfaces
#define if_nametoindex fakeIndex
#define setsockopt fakeOption
#define fcntl fakeFlags
#define bind fakeBind
#define listen fakeListen
#define poll fakePoll
#define getsockopt fakeStatus
#define accept fakeAccept
#define inet_pton fakeInetPton
#undef ntohl
#undef htons
#undef ntohs
#define ntohl(x) (x)
#define htons(x) (x)
#define ntohs(x) (x)
#define sockaddr sockaddr_in
#define sa_family sin_family
#define socklen_t unsigned int
#define IP_BOUND_IF 25
#define SO_NOSIGPIPE 0x1022
#ifndef CLOCK_MONOTONIC
#define CLOCK_MONOTONIC 1
#endif
enum {
    AF_INET = 2, SOCK_DGRAM = 1, SOCK_STREAM = 2,
    IFF_UP = 1, IFF_POINTOPOINT = 4, IPPROTO_IP = 0, SOL_SOCKET = 1, SO_ERROR = 4,
    POLLIN = 1, POLLOUT = 2, POLLHUP = 4, POLLNVAL = 8, POLLERR = 16,
    F_GETFL = 1, F_SETFL = 2, O_NONBLOCK = 4
};
struct in_addr { uint32_t s_addr; };
struct sockaddr_in {
    uint16_t sin_family, sin_port;
    struct in_addr sin_addr;
    int sin_len;
};
struct ifaddrs {
    const char *ifa_name;
    unsigned ifa_flags;
    struct sockaddr *ifa_addr;
    struct ifaddrs *ifa_next;
};
struct pollfd { int fd; short events, revents; };
struct timespec { int64_t tv_sec, tv_nsec; };

static int clock_gettime(int clock, struct timespec *out) {
    REQUIRE(clock == CLOCK_MONOTONIC);
    if (scenario == clockError) return -1;
    out->tv_sec = clockMs / 1000;
    out->tv_nsec = (clockMs % 1000) * 1000000;
    return 0;
}

static int inet_pton(int family, const char *ip, struct in_addr *out) {
    REQUIRE(family == AF_INET && !strcmp(ip, "10.7.0.1"));
    out->s_addr = target;
    return 1;
}

static int socket(int family, int kind, int protocol) {
    REQUIRE(family == AF_INET && protocol == 0);
    int fd = ++allocated;
    REQUIRE((fd == udpFD && kind == SOCK_DGRAM) ||
            ((fd == serverFD || fd == clientFD) && kind == SOCK_STREAM));
    if (fd == clientFD && scenario == socketFailed) return -1;
    handles |= 1 << fd;
    return fd;
}

static int connect(int fd, const struct sockaddr *ip, socklen_t length) {
    REQUIRE(ip->sa_family == AF_INET && ip->sin_addr.s_addr == target && length == sizeof(*ip));
    if (fd == udpFD) {
        REQUIRE(ip->sin_port == 49152);
        return scenario == noRoute ? -1 : 0;
    }
    REQUIRE(routed && fd == clientFD && pinned[fd] && ip->sin_port == serverPort);
    REQUIRE(++dialed == 1);
    if (scenario == routeLost) { errno = 0; return -1; }
    if (scenario == immediate) return 0;
    errno = EINPROGRESS;
    return -1;
}

static int close(int fd) {
    REQUIRE(handles & (1 << fd));
    handles &= ~(1 << fd);
    return 0;
}

static int getsockname(int fd, struct sockaddr *sock, socklen_t *length) {
    REQUIRE(*length == sizeof(*sock));
    sock->sa_family = AF_INET;
    sock->sin_addr.s_addr = address;
    sock->sin_port = fd == serverFD ? serverPort : clientPort;
    if (scenario == wildcard && fd == serverFD) sock->sin_addr.s_addr = 0;
    if (scenario == lowPort && fd == serverFD) sock->sin_port = 8080;
    if (scenario == portConflict && fd == clientFD) sock->sin_port = serverPort;
    return scenario == noLocalAddress ? -1 : 0;
}

static int getifaddrs(struct ifaddrs **list) {
    static struct ifaddrs x, y;
    static struct sockaddr a, b;
    if (scenario == interfaceError) return -1;
    a.sa_family = b.sa_family = AF_INET;
    a.sin_addr.s_addr = address;
    b.sin_addr.s_addr = scenario == peerIsLocal ? target : scenario == ambiguous ? address : 0xc6120009u;
    x = (struct ifaddrs){ scenario == wrongInterface ? "en3" : "utun12",
                         IFF_POINTOPOINT | (scenario == down ? 0 : IFF_UP), &a, &y };
    y = (struct ifaddrs){ "utun7", IFF_UP | IFF_POINTOPOINT, &b, NULL };
    *list = &x;
    return 0;
}

static void freeifaddrs(struct ifaddrs *x) { REQUIRE(x); }

static unsigned int if_nametoindex(const char *name) {
    REQUIRE(!strcmp(name, "utun12"));
    routed = 1;
    return scenario == missingIndex ? 0 : 42;
}

static int setsockopt(int fd, int level, int option, const void *value, socklen_t size) {
    if (level == IPPROTO_IP) {
        REQUIRE(size == sizeof(unsigned int) && option == IP_BOUND_IF && *(const unsigned int *)value == 42);
        if (scenario == unscoped) return -1;
        pinned[fd] = 1;
    } else {
        REQUIRE(level == SOL_SOCKET && option == SO_NOSIGPIPE && *(const int *)value == 1);
        noSignal[fd] = 1;
    }
    return 0;
}

static int fcntl(int fd, int op, int value) {
    if (op == F_GETFL) return 0;
    REQUIRE(op == F_SETFL && value == O_NONBLOCK);
    nonblocking[fd] = 1;
    return 0;
}

static int bind(int fd, const struct sockaddr *ip, socklen_t length) {
    REQUIRE(routed && pinned[fd] && noSignal[fd] && nonblocking[fd]);
    REQUIRE(address && ip->sin_addr.s_addr == address && ip->sin_port == 0 && length == sizeof(*ip));
    return 0;
}

static int listen(int fd, int backlog) {
    REQUIRE(fd == serverFD && backlog == 1);
    return 0;
}

static int poll(struct pollfd *fds, int count, int ms) {
    REQUIRE(dialed && ms > 0 && ms + clockMs <= 1500);
    REQUIRE(++pollCount <= 12 && fds[0].fd == serverFD);
    fds[0].revents = fds[1].revents = 0;
    if (scenario == timeout || (scenario == proxyAckOnly && count == 1)) {
        clockMs += ms;
        return 0;
    }
    if (scenario == repeatedInterrupt || (scenario == interrupted && pollCount == 1)) {
        errno = EINTR;
        clockMs += 300;
        return -1;
    }
    if (scenario == listenerFirst && pollCount == 1) {
        fds[0].revents = POLLIN;
        return 1;
    }
    if (count == 2) {
        REQUIRE(fds[1].fd == clientFD);
        fds[1].revents = POLLOUT;
        if (scenario == proxyAckOnly || scenario == delayed) {
            clockMs += 407;
            return 1;
        }
    }
    fds[0].revents = POLLIN;
    return count;
}

static int getsockopt(int fd, int level, int key, void *out, socklen_t *length) {
    REQUIRE(fd == clientFD && level == SOL_SOCKET && key == SO_ERROR && *length == sizeof(int));
    *(int *)out = scenario == refused ? 1 : 0;
    return 0;
}

static int accept(int fd, struct sockaddr *ip, socklen_t *length) {
    REQUIRE(fd == serverFD && *length == sizeof(*ip));
    if (scenario == acceptFailed) { errno = 0; return -1; }
    handles |= 1 << acceptedFD;
    ip->sa_family = AF_INET;
    ip->sin_port = scenario == unexpectedPort ? clientPort + 100 : clientPort;
    ip->sin_addr.s_addr = scenario == unexpectedSource ? 0x0a070002u : target;
    return acceptedFD;
}

#include "SkyLoopBody.h"

static void check(int which, uint32_t source, int expected) {
    scenario = which;
    address = source;
    handles = allocated = clockMs = routed = pollCount = dialed = 0;
    memset(pinned, 0, sizeof(pinned));
    memset(noSignal, 0, sizeof(noSignal));
    memset(nonblocking, 0, sizeof(nonblocking));
    int result = SkyLoopCheck();
    REQUIRE(result == expected);
    REQUIRE(!handles && clockMs <= 1500);
    if (result == 1) REQUIRE(!dialed);
}

int main(void) {
    const int expected[] = {
        [success] = 0, [wrongInterface] = 1, [down] = 1, [peerIsLocal] = 1,
        [socketFailed] = 3, [noRoute] = 1, [unexpectedSource] = 2, [unexpectedPort] = 2,
        [proxyAckOnly] = 2, [refused] = 2, [unscoped] = 3, [interrupted] = 0,
        [interfaceError] = 3, [wildcard] = 1, [lowPort] = 1, [clockError] = 3,
        [routeLost] = 2, [immediate] = 0, [delayed] = 0, [acceptFailed] = 3,
        [timeout] = 2, [ambiguous] = 1, [repeatedInterrupt] = 2, [missingIndex] = 1,
        [noLocalAddress] = 3, [portConflict] = 1, [listenerFirst] = 0
    };
    REQUIRE(sizeof(expected) / sizeof(expected[0]) == scenarioCount);
    for (int i = 0; i < scenarioCount; ++i) check(i, 0xc6120002u, expected[i]);
    const uint32_t good[] = {
        0x0a070101u, 0xac100001u, 0xac1fffffu, 0xc0a8ffffu,
        0x64400000u, 0x647fffffu, 0xc6120001u, 0xc613ffffu
    };
    const uint32_t bad[] = {
        0, target, 0x7f000001u, 0x08080808u, 0xac200001u,
        0x643fffffu, 0x64800000u, 0xc611ffffu, 0xc6140000u
    };
    for (size_t i = 0; i < sizeof(good)/sizeof(good[0]); ++i) check(success, good[i], 0);
    for (size_t i = 0; i < sizeof(bad)/sizeof(bad[0]); ++i) check(success, bad[i], 1);
    printf("PASS: %d scenarios and 17 address cases. No real network.\n", scenarioCount);
    return 0;
}
