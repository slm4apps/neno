/* Forks a child, then both loop forever: a forced timeout must leave neither behind. */
#include <unistd.h>
int main(void) { fork(); for (;;) sleep(1); }
