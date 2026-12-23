// 가짜 엔진. 네트워크를 쓰지 않고 실제 엔진의 출력 순서만 흉내 낸다. username 값으로 상황을 고른다.
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static volatile sig_atomic_t stop;
static void on(int s) { (void)s; stop = 1; }
static void say(const char *s) { puts(s); fflush(stdout); }
int main(int argc, char **argv) {
    char line[1024], user[256] = ""; int keys = 0;
    if (argc != 3 || strcmp(argv[1], "-c") || strcmp(argv[2], "/dev/stdin")) return 64;
    while (fgets(line, sizeof line, stdin)) { keys++; sscanf(line, "username = %255s", user); }
    if (keys != 9) return 65;
    if (!strcmp(user, "badcert")) { say("ERROR:  Gateway certificate validation failed, and the certificate digest is not in the local whitelist."); return 1; }
    signal(SIGTERM, !strcmp(user, "stubborn") ? SIG_IGN : on);
    if (!strcmp(user, "hang") || !strcmp(user, "stubborn")) { while (!stop) usleep(20000); return 1; }
    say("INFO:   Connected to gateway.");
    if (!strcmp(user, "badauth")) { say("ERROR:  Could not authenticate to gateway. Please check the password, client certificate, etc."); say("INFO:   Logged out."); return 1; }
    say("INFO:   Authenticated."); say("INFO:   Remote gateway has allocated a VPN.");
    say("INFO:   Got addresses: [192.0.2.10], ns [0.0.0.0, 0.0.0.0]");
    say("add host 192.0.2.1: gateway 198.51.100.1"); say("INFO:   Tunnel is up and running.");
    if (!strcmp(user, "drop")) { usleep(300000); say("INFO:   Cancelling threads..."); return 1; }
    if (!strcmp(user, "crash")) { usleep(300000); raise(SIGKILL); }
    while (!stop) usleep(20000);
    say("INFO:   Logged out."); return 0;
}
