#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

extern "C" bool activate_process(int pid);

int main(int argc, char** argv) {
  if (argc < 2) {
    return 2;
  }
  const int pid = atoi(argv[1]);
  bool ok = false;
  for (int i = 0; i < 30; ++i) {
    ok = activate_process(pid) || ok;
    usleep(40000);
  }
  return ok ? 0 : 1;
}
