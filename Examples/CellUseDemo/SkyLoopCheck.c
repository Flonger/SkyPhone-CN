// Local modification: verify a reflected TCP handshake on this iPhone.
#include "SkyLoopCheck.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

enum { verified = 0, wrongRoute = 1, notReflected = 2, systemError = 3 };

static int64_t nowMillis(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) != 0) return -1;
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

// Narrow the check to private or synthetic VPN addresses. Never listen
// on a wildcard, a Wi-Fi/cellular address or a publicly routable IP.
static int allowedSource(struct in_addr address) {
    const uint32_t ip = ntohl(address.s_addr);
    return (ip >> 24) == 10 || (ip >> 20) == 0xac1 || (ip >> 16) == 0xc0a8 ||
           (ip >> 22) == 0x191 || (ip >> 17) == 0x6309; // 100.64/10, 198.18/15
}

static int isTunnel(const char *name) {
    if (!name || strncmp(name, "utun", 4) != 0 || !name[4]) return 0;
    for (name += 4; *name; ++name) {
        if (*name < '0' || *name > '9') return 0;
    }
    return 1;
}

static int localAddress(int fd, struct sockaddr_in *address) {
    socklen_t length = sizeof(*address);
    return getsockname(fd, (struct sockaddr *)address, &length) == 0 &&
           length == sizeof(*address) && address->sin_family == AF_INET;
}

// A connected UDP socket asks the kernel to select an IPv4 route. No
// datagram is written. A utun by itself cannot prove that reflection is on.
static int routeFor(const struct sockaddr_in *peer, struct sockaddr_in *source,
                    unsigned int *index) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return systemError;
    int routed = connect(fd, (const struct sockaddr *)peer, sizeof(*peer)) == 0;
    int found = routed && localAddress(fd, source);
    close(fd);
    if (!routed) return wrongRoute;
    if (!found) return systemError;
    if (!allowedSource(source->sin_addr) ||
        source->sin_addr.s_addr == peer->sin_addr.s_addr) return wrongRoute;
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) return systemError;
    int result = wrongRoute;
    *index = 0;
    for (const struct ifaddrs *item = list; item; item = item->ifa_next) {
        if (!item->ifa_addr || item->ifa_addr->sa_family != AF_INET) continue;
        const struct sockaddr_in *address = (const struct sockaddr_in *)item->ifa_addr;
        if (address->sin_addr.s_addr == peer->sin_addr.s_addr) {
            result = wrongRoute;
            break;
        }
        if (address->sin_addr.s_addr != source->sin_addr.s_addr) continue;
        if (!isTunnel(item->ifa_name) || !(item->ifa_flags & IFF_UP) ||
            !(item->ifa_flags & IFF_POINTOPOINT) || *index != 0) {
            result = wrongRoute;
            break;
        }
        *index = if_nametoindex(item->ifa_name);
        if (!*index) { result = wrongRoute; break; }
        result = verified;
    }
    freeifaddrs(list);
    source->sin_port = 0; // kernel-selected ephemeral port
    return result;
}

static int pinSocket(int fd, unsigned int index, const struct sockaddr_in *source) {
    if (fd < 0) return 0;
#ifdef IP_BOUND_IF
    if (setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, sizeof(index)) != 0) return 0;
#else
    (void)index;
    return 0; // Do not fall back to an unscoped route.
#endif
#ifdef SO_NOSIGPIPE
    int yes = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes)) != 0) return 0;
#endif
    int flags = fcntl(fd, F_GETFL, 0);
    return flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 &&
           bind(fd, (const struct sockaddr *)source, sizeof(*source)) == 0;
}

static int checkHandshake(int listener, int client, struct sockaddr_in peer,
                          const struct sockaddr_in *source, int64_t deadline) {
    struct sockaddr_in bound = {0}, sender = {0};
    if (listen(listener, 1) != 0 || !localAddress(listener, &bound) ||
        !localAddress(client, &sender)) return systemError;
    if (bound.sin_addr.s_addr != source->sin_addr.s_addr ||
        sender.sin_addr.s_addr != source->sin_addr.s_addr ||
        ntohs(bound.sin_port) < 49152 || !sender.sin_port ||
        sender.sin_port == bound.sin_port) return wrongRoute;
    peer.sin_port = bound.sin_port;
    // A VPN could acknowledge the outbound SYN itself. Only a matching
    // incoming connection to our own listener counts as reflection.
    int connected = connect(client, (const struct sockaddr *)&peer, sizeof(peer)) == 0;
    if (!connected && errno != EINPROGRESS) return notReflected;
    struct pollfd fds[2] = {
        { .fd = listener, .events = POLLIN },
        { .fd = client, .events = POLLOUT }
    };
    while (1) {
        int64_t now = nowMillis();
        if (now < 0) return systemError;
        if (now >= deadline) return notReflected;
        int count = poll(fds, connected ? 1 : 2, (int)(deadline - now));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) return systemError;
        if (!count) return notReflected;
        if (fds[0].revents & (POLLERR | POLLHUP | POLLNVAL)) return systemError;
        if (!connected && fds[1].revents) {
            int error = 0;
            socklen_t length = sizeof(error);
            if (getsockopt(client, SOL_SOCKET, SO_ERROR, &error, &length) != 0) return systemError;
            if (error || !(fds[1].revents & POLLOUT)) return notReflected;
            connected = 1;
        }
        if (!connected || !(fds[0].revents & POLLIN)) continue;
        struct sockaddr_in remote = {0};
        socklen_t length = sizeof(remote);
        int accepted = accept(listener, (struct sockaddr *)&remote, &length);
        if (accepted < 0 && (errno == EAGAIN || errno == EINTR)) continue;
        if (accepted < 0) return systemError;
        close(accepted);
        return length == sizeof(remote) && remote.sin_family == AF_INET &&
               remote.sin_addr.s_addr == peer.sin_addr.s_addr &&
               remote.sin_port == sender.sin_port ? verified : notReflected;
    }
}

int SkyLoopCheck(void) {
    int64_t start = nowMillis();
    if (start < 0) return systemError;
    struct sockaddr_in peer = {0}, source = {0};
#ifdef __APPLE__
    peer.sin_len = sizeof(peer);
#endif
    peer.sin_family = AF_INET;
    peer.sin_port = htons(49152);
    if (inet_pton(AF_INET, "10.7.0.1", &peer.sin_addr) != 1) return systemError;
    unsigned int index = 0;
    int result = routeFor(&peer, &source, &index);
    if (result != verified) return result;
    int listener = socket(AF_INET, SOCK_STREAM, 0);
    int client = socket(AF_INET, SOCK_STREAM, 0);
    if (pinSocket(listener, index, &source) && pinSocket(client, index, &source)) {
        result = checkHandshake(listener, client, peer, &source, start + 1500);
    } else {
        result = systemError;
    }
    if (client >= 0) close(client);
    if (listener >= 0) close(listener);
    return result;
}
