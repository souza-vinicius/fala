#import <AppKit/AppKit.h>

#include <spawn.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/wait.h>

extern char** environ;

extern "C" bool activate_process(int pid) {
  @autoreleasepool {
    NSRunningApplication* app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (app == nil) {
      return false;
    }
    return [app activateWithOptions:NSApplicationActivateAllWindows];
  }
}

extern "C" void focus_self(void) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    static NSWindow* window = nil;
    if (window == nil) {
      window = [[NSWindow alloc] initWithContentRect:NSMakeRect(40, 40, 120, 40)
                                           styleMask:NSWindowStyleMaskTitled
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
      window.title = @"Fala";
    }
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    char pid_text[32];
    snprintf(pid_text, sizeof pid_text, "%d", getpid());
    char* argv[] = {const_cast<char*>("./tests/activate_pid"), pid_text, nullptr};
    pid_t child = -1;
    posix_spawn(&child, "./tests/activate_pid", nullptr, nullptr, argv, environ);
    [NSTimer scheduledTimerWithTimeInterval:1.4 repeats:NO block:^(NSTimer*) {
      [NSApp stop:nil];
      NSEvent* event = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                         location:NSZeroPoint
                                    modifierFlags:0
                                        timestamp:0
                                     windowNumber:0
                                          context:nil
                                          subtype:0
                                            data1:0
                                            data2:0];
      [NSApp postEvent:event atStart:NO];
    }];
    [NSApp run];
    if (child > 0) {
      waitpid(child, nullptr, 0);
    }
  }
}
