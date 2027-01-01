#include "moonbit.h"
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static char **heme_g_argv = NULL;
static int heme_g_argc = 0;
static int heme_g_argv_ready = 0;

static void heme_init_argv(void) {
  if (heme_g_argv_ready) return;
  heme_g_argv_ready = 1;
  FILE *f = fopen("/proc/self/cmdline", "rb");
  if (!f) return;
  size_t cap = 4096;
  size_t len = 0;
  char *buf = (char *)malloc(cap);
  if (!buf) {
    fclose(f);
    return;
  }
  for (;;) {
    if (len + 1024 > cap) {
      cap *= 2;
      char *nb = (char *)realloc(buf, cap);
      if (!nb) {
        free(buf);
        fclose(f);
        return;
      }
      buf = nb;
    }
    size_t n = fread(buf + len, 1, cap - len, f);
    len += n;
    if (n == 0) break;
  }
  fclose(f);
  int count = 0;
  for (size_t i = 0; i < len; i++) {
    if (buf[i] == '\0') count++;
  }
  if (count == 0) {
    free(buf);
    return;
  }
  heme_g_argv = (char **)malloc((size_t)count * sizeof(char *));
  if (!heme_g_argv) {
    free(buf);
    return;
  }
  size_t pos = 0;
  int idx = 0;
  while (pos < len && idx < count) {
    heme_g_argv[idx++] = buf + pos;
    while (pos < len && buf[pos] != '\0') pos++;
    pos++;
  }
  heme_g_argc = idx;
}

static moonbit_bytes_t heme_bytes_from_buf(const void *src, size_t n) {
  if (n > (size_t)INT32_MAX) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t out = moonbit_make_bytes((int32_t)n, 0);
  if (n > 0 && src) {
    memcpy(out, src, n);
  }
  return out;
}

int32_t heme_host_argc(void) {
  heme_init_argv();
  return (int32_t)heme_g_argc;
}

moonbit_bytes_t heme_host_argv(int32_t index) {
  heme_init_argv();
  if (index < 0 || index >= heme_g_argc || !heme_g_argv[index]) {
    return moonbit_make_bytes(0, 0);
  }
  const char *s = heme_g_argv[index];
  return heme_bytes_from_buf(s, strlen(s));
}

moonbit_bytes_t heme_host_read_file(moonbit_bytes_t path_bytes) {
  int32_t plen = Moonbit_array_length(path_bytes);
  char *path = (char *)malloc((size_t)plen + 1);
  if (!path) {
    const char *msg = "out of memory";
    size_t mlen = strlen(msg);
    moonbit_bytes_t err = moonbit_make_bytes((int32_t)(mlen + 1), 0);
    err[0] = 0;
    memcpy(err + 1, msg, mlen);
    return err;
  }
  if (plen > 0) memcpy(path, path_bytes, (size_t)plen);
  path[plen] = '\0';
  FILE *f = fopen(path, "rb");
  if (!f) {
    const char *msg = strerror(errno);
    size_t mlen = strlen(msg);
    moonbit_bytes_t err = moonbit_make_bytes((int32_t)(mlen + 1), 0);
    err[0] = 0;
    memcpy(err + 1, msg, mlen);
    free(path);
    return err;
  }
  free(path);
  size_t cap = 4096;
  size_t len = 0;
  uint8_t *buf = (uint8_t *)malloc(cap);
  if (!buf) {
    fclose(f);
    moonbit_bytes_t err = moonbit_make_bytes(1, 0);
    err[0] = 0;
    return err;
  }
  for (;;) {
    if (len >= (size_t)INT32_MAX - 1) {
      free(buf);
      fclose(f);
      const char *msg = "file too large";
      size_t mlen = strlen(msg);
      moonbit_bytes_t err = moonbit_make_bytes((int32_t)(mlen + 1), 0);
      err[0] = 0;
      memcpy(err + 1, msg, mlen);
      return err;
    }
    if (len + 4096 > cap) {
      size_t new_cap = cap > ((size_t)INT32_MAX - 1) / 2 ? ((size_t)INT32_MAX - 1) : cap * 2;
      if (new_cap <= cap) {
        free(buf);
        fclose(f);
        const char *msg = "file too large";
        size_t mlen = strlen(msg);
        moonbit_bytes_t err = moonbit_make_bytes((int32_t)(mlen + 1), 0);
        err[0] = 0;
        memcpy(err + 1, msg, mlen);
        return err;
      }
      cap = new_cap;
      uint8_t *nb = (uint8_t *)realloc(buf, cap);
      if (!nb) {
        free(buf);
        fclose(f);
        moonbit_bytes_t err = moonbit_make_bytes(1, 0);
        err[0] = 0;
        return err;
      }
      buf = nb;
    }
    size_t n = fread(buf + len, 1, cap - len, f);
    len += n;
    if (n == 0) break;
  }
  fclose(f);
  if (len >= (size_t)INT32_MAX) {
    free(buf);
    const char *msg = "file too large";
    size_t mlen = strlen(msg);
    moonbit_bytes_t err = moonbit_make_bytes((int32_t)(mlen + 1), 0);
    err[0] = 0;
    memcpy(err + 1, msg, mlen);
    return err;
  }
  moonbit_bytes_t out = moonbit_make_bytes((int32_t)(len + 1), 0);
  out[0] = 1;
  if (len > 0) memcpy(out + 1, buf, len);
  free(buf);
  return out;
}

moonbit_bytes_t heme_host_read_stdin(void) {
  size_t cap = 4096;
  size_t len = 0;
  uint8_t *buf = (uint8_t *)malloc(cap);
  if (!buf) {
    return moonbit_make_bytes(0, 0);
  }
  for (;;) {
    if (len >= (size_t)INT32_MAX) {
      break;
    }
    if (len + 4096 > cap) {
      size_t new_cap = cap > (size_t)INT32_MAX / 2 ? (size_t)INT32_MAX : cap * 2;
      if (new_cap <= cap) {
        break;
      }
      cap = new_cap;
      uint8_t *nb = (uint8_t *)realloc(buf, cap);
      if (!nb) {
        free(buf);
        return moonbit_make_bytes(0, 0);
      }
      buf = nb;
    }
    size_t n = fread(buf + len, 1, cap - len, stdin);
    len += n;
    if (n == 0) break;
  }
  moonbit_bytes_t out = heme_bytes_from_buf(buf, len);
  free(buf);
  return out;
}

void heme_host_write_stdout(moonbit_bytes_t data) {
  int32_t n = Moonbit_array_length(data);
  if (n > 0) {
    (void)fwrite(data, 1, (size_t)n, stdout);
  }
  fflush(stdout);
}

void heme_host_write_stderr(moonbit_bytes_t data) {
  int32_t n = Moonbit_array_length(data);
  if (n > 0) {
    (void)fwrite(data, 1, (size_t)n, stderr);
  }
  fflush(stderr);
}

void heme_host_exit(int32_t code) {
  fflush(stdout);
  fflush(stderr);
  exit(code);
}

uint64_t heme_host_monotonic_ns(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
    return 0;
  }
  return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}
