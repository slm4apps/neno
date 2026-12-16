/* Tries an outbound TCP connect to 1.1.1.1:80 and to 127.0.0.1:<port>; prints the result of each. */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <unistd.h>
static int try_connect(const char *ip, int port) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    int r = connect(s, (void *)&a, sizeof a);
    close(s);
    return r;
}
int main(int argc, char **argv) {
    printf("outbound 1.1.1.1:80 -> %s\n", try_connect("1.1.1.1", 80) == 0 ? "CONNECTED" : "blocked");
    printf("loopback 127.0.0.1:%s -> %s\n", argv[1], try_connect("127.0.0.1", atoi(argv[1])) == 0 ? "connected" : "refused");
    return 0;
}
