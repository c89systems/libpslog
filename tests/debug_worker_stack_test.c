#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <features.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

#define REQUIRE(condition)                                                     \
  do {                                                                         \
    if (!(condition)) {                                                        \
      fprintf(stderr, "worker stack check failed: %s\n", #condition);          \
      exit(EXIT_FAILURE);                                                      \
    }                                                                          \
  } while (0)

struct stack_check {
  size_t size;
  int nest;
  int fault;
};

static void *check_worker(void *arg) {
  const struct stack_check *check = arg;
  pthread_attr_t actual;
  pthread_t nested;
  void *base;
  size_t size;
  size_t guard;

  REQUIRE(pthread_getattr_np(pthread_self(), &actual) == 0);
  REQUIRE(pthread_attr_getstack(&actual, &base, &size) == 0);
  REQUIRE(pthread_attr_getguardsize(&actual, &guard) == 0);
  REQUIRE(pthread_attr_destroy(&actual) == 0);
  REQUIRE(size == check->size);
  REQUIRE(guard > 0);

  if (check->nest) {
    struct stack_check child = {check->size, 0, 0};
    REQUIRE(pthread_create(&nested, NULL, check_worker, &child) == 0);
    REQUIRE(pthread_join(nested, NULL) == 0);
  }
  if (check->fault) {
    /* Let the parent observe the guard fault even under AddressSanitizer. */
    REQUIRE(signal(SIGSEGV, SIG_DFL) != SIG_ERR);
    /* glibc x86-64 owns the inaccessible guard immediately below the stack. */
    *(volatile unsigned char *)((uintptr_t)base - 1u) = 0;
  }
  return NULL;
}

int main(int argc, char **argv) {
  struct stack_check defaults = {128u * 1024u, 1, 0};
  struct stack_check explicit = {512u * 1024u, 0, 0};
  struct stack_check guard = {128u * 1024u, 0, 1};
  struct rlimit main_limit;
  pthread_attr_t attributes;
  pthread_t worker;
  char limit[32];
  pid_t child;
  int status;

  REQUIRE(getrlimit(RLIMIT_STACK, &main_limit) == 0);
  snprintf(limit, sizeof limit, "%llu",
           (unsigned long long)main_limit.rlim_cur);
  if (argc == 2) {
    REQUIRE(strcmp(limit, argv[1]) == 0);
    REQUIRE(pthread_create(&worker, NULL, check_worker, &defaults) == 0);
    REQUIRE(pthread_join(worker, NULL) == 0);
    return 0;
  }

  REQUIRE(pthread_create(&worker, NULL, check_worker, &defaults) == 0);
  REQUIRE(pthread_join(worker, NULL) == 0);

  child = fork();
  REQUIRE(child >= 0);
  if (child == 0) {
    execl(argv[0], argv[0], limit, (char *)NULL);
    _exit(1);
  }
  REQUIRE(waitpid(child, &status, 0) == child);
  REQUIRE(WIFEXITED(status) && WEXITSTATUS(status) == 0);

  child = fork();
  REQUIRE(child >= 0);
  if (child == 0) {
    const struct rlimit no_core = {0, 0};
    REQUIRE(setrlimit(RLIMIT_CORE, &no_core) == 0);
    REQUIRE(pthread_create(&worker, NULL, check_worker, &guard) == 0);
    REQUIRE(pthread_join(worker, NULL) == 0);
    _exit(1);
  }
  REQUIRE(waitpid(child, &status, 0) == child);
  REQUIRE(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV);

  /* Keep the larger stack out of the cache until the default and guard checks
   * finish. glibc before 2.34 cannot disable reuse with the tunable. */
  REQUIRE(pthread_attr_init(&attributes) == 0);
  REQUIRE(pthread_attr_setstacksize(&attributes, explicit.size) == 0);
  REQUIRE(pthread_create(&worker, &attributes, check_worker, &explicit) == 0);
  REQUIRE(pthread_join(worker, NULL) == 0);
  REQUIRE(pthread_attr_destroy(&attributes) == 0);
  if (__GLIBC_PREREQ(2, 34)) {
    const char *tunables = getenv("GLIBC_TUNABLES");
    REQUIRE(tunables && strstr(tunables, "glibc.pthread.stack_cache_size=0"));
    /* A default worker after a larger one checks that caching is disabled. */
    REQUIRE(pthread_create(&worker, NULL, check_worker, &defaults) == 0);
    REQUIRE(pthread_join(worker, NULL) == 0);
  }
  return 0;
}
