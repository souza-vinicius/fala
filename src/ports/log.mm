#import <os/log.h>

extern "C" void fala_log_line(const char* line) {
  if (line == nullptr || line[0] == '\0') {
    return;
  }
  // %{public}s guarda os bytes UTF-8. O %s do NSLog lia na codificação do sistema.
  static const os_log_t log = os_log_create("com.fala.Fala", "app");
  os_log(log, "%{public}s", line);
}
