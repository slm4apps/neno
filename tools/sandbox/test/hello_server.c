/* Trivial HTTP server: replies "hello from neno\n" on the port in NENO_PORT (default 8080). */
#include <arpa/inet.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(void) {
  const char *p = getenv("NENO_PORT");
  int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
  setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(p ? atoi(p) : 8080)};
  bind(s, (struct sockaddr *)&a, sizeof a);
  listen(s, 8);
  const char *r = "HTTP/1.1 200 OK\r\nContent-Length: 16\r\nConnection: close\r\n\r\nhello from neno\n";
  for (;;) { int c = accept(s, 0, 0); char b[1024]; read(c, b, sizeof b); write(c, r, strlen(r)); close(c); }
}
