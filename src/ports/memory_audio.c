#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static unsigned char* audio_bytes;
static size_t audio_len;

__attribute__((constructor)) static void load_audio(void) {
  const char* fd_text = getenv("FALA_AUDIO_FD");
  if (fd_text == NULL || fd_text[0] == '\0') {
    return;
  }
  const int fd = atoi(fd_text);
  size_t cap = 4096;
  audio_bytes = malloc(cap);
  if (audio_bytes == NULL) {
    return;
  }
  while (1) {
    if (audio_len == cap) {
      cap *= 2;
      unsigned char* grown = realloc(audio_bytes, cap);
      if (grown == NULL) {
        return;
      }
      audio_bytes = grown;
    }
    const ssize_t n = read(fd, audio_bytes + audio_len, cap - audio_len);
    if (n < 0) {
      if (errno == EINTR) {
        continue;
      }
      break;
    }
    if (n == 0) {
      break;
    }
    audio_len += (size_t)n;
  }
  close(fd);
}

static int open_flags(const char* mode) {
  int read = 0;
  int write = 0;
  int append = 0;
  int truncate = 0;
  int create = 0;
  for (const char* p = mode; *p != '\0'; ++p) {
    if (*p == 'r') {
      read = 1;
    } else if (*p == 'w') {
      write = 1;
      truncate = 1;
      create = 1;
    } else if (*p == 'a') {
      write = 1;
      append = 1;
      create = 1;
    } else if (*p == '+') {
      read = 1;
      write = 1;
    }
  }
  int flags = O_RDONLY;
  if (read && write) {
    flags = O_RDWR;
  } else if (write) {
    flags = O_WRONLY;
  }
  if (append) {
    flags |= O_APPEND;
  }
  if (truncate) {
    flags |= O_TRUNC;
  }
  if (create) {
    flags |= O_CREAT;
  }
  return flags;
}

static FILE* fopen_audio(const char* path, const char* mode) {
  if (path != NULL && mode != NULL && strcmp(path, "fala-memory-audio") == 0 && audio_bytes != NULL) {
    return fmemopen(audio_bytes, audio_len, "rb");
  }
  if (path == NULL || mode == NULL) {
    return NULL;
  }
  const int fd = open(path, open_flags(mode), 0666);
  if (fd < 0) {
    return NULL;
  }
  FILE* file = fdopen(fd, mode);
  if (file == NULL) {
    close(fd);
  }
  return file;
}

#define DYLD_INTERPOSE(_replacement, _replacee) \
  __attribute__((used)) static struct { \
    const void* replacement; \
    const void* replacee; \
  } _interpose_##_replacee __attribute__((section("__DATA,__interpose"))) = { \
      (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee};

DYLD_INTERPOSE(fopen_audio, fopen)
