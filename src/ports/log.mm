#import <Foundation/Foundation.h>

extern "C" void fala_log_line(const char* line) {
  if (line == nullptr || line[0] == '\0') {
    return;
  }
  NSLog(@"%s", line);
}
