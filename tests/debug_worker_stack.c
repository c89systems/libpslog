#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#if defined(__GLIBC__)
/* This is linked only into test applications, before any worker is created. */
static void __attribute__((constructor)) configure_worker_stack(void) {
  pthread_attr_t defaults;
  const char *operation = "pthread_getattr_default_np";
  int error = pthread_getattr_default_np(&defaults);

  if (error == 0) {
    operation = "pthread_attr_setstacksize";
    error = pthread_attr_setstacksize(&defaults, 128u * 1024u);
    if (error == 0) {
      operation = "pthread_setattr_default_np";
      error = pthread_setattr_default_np(&defaults);
    }
    pthread_attr_destroy(&defaults);
  }
  if (error != 0) {
    fprintf(stderr, "%s failed (error %d)\n", operation, error);
    exit(EXIT_FAILURE);
  }
}
#endif
