#import <Cocoa/Cocoa.h>

#include <stdio.h>
#include <string.h>

static NSWindow* g_window = nil;
static NSTextView* g_view = nil;
static NSSecureTextField* g_secure = nil;
static NSButton* g_button = nil;

static void show(NSString* mode) {
  if ([mode isEqualToString:@"foco"]) {
    [NSApp activateIgnoringOtherApps:YES];
    [g_window makeKeyAndOrderFront:nil];
    [g_window makeFirstResponder:g_view];
    printf("READY %d\n", getpid());
    fflush(stdout);
    return;
  }
  g_view.string = @"abcdef";
  [g_view setSelectedRange:NSMakeRange(3, 0)];
  NSResponder* responder = g_view;
  if ([mode isEqualToString:@"selection"]) {
    [g_view setSelectedRange:NSMakeRange(2, 2) affinity:NSSelectionAffinityUpstream stillSelecting:NO];
  } else if ([mode isEqualToString:@"empty"]) {
    g_view.string = @"";
    [g_view setSelectedRange:NSMakeRange(0, 0)];
  } else if ([mode isEqualToString:@"password"]) {
    responder = g_secure;
  } else if ([mode isEqualToString:@"blank"]) {
    responder = g_button;
  }
  [NSApp activateIgnoringOtherApps:YES];
  [g_window makeKeyAndOrderFront:nil];
  [g_window makeFirstResponder:responder];
  printf("READY %d\n", getpid());
  fflush(stdout);
}

int main(int argc, char** argv) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    g_window = [[NSWindow alloc] initWithContentRect:NSMakeRect(240, 240, 360, 80)
                                           styleMask:NSWindowStyleMaskTitled
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    g_window.title = @"FalaCampo";
    g_view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 360, 80)];
    g_window.contentView = g_view;
    g_secure = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(8, 8, 200, 24)];
    g_button = [[NSButton alloc] initWithFrame:NSMakeRect(220, 8, 80, 24)];
    g_button.title = @"nada";
    [g_view addSubview:g_secure];
    [g_view addSubview:g_button];
    const NSTimeInterval life = (argc > 1 && strcmp(argv[1], "longo") == 0) ? 900 : 180;
    [NSTimer scheduledTimerWithTimeInterval:life repeats:NO block:^(NSTimer*) { [NSApp terminate:nil]; }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
      char line[64];
      while (fgets(line, sizeof line, stdin) != nullptr) {
        NSString* mode = @"caret";
        if (strncmp(line, "selection", 9) == 0) {
          mode = @"selection";
        } else if (strncmp(line, "foco", 4) == 0) {
          mode = @"foco";
        } else if (strncmp(line, "empty", 5) == 0) {
          mode = @"empty";
        } else if (strncmp(line, "password", 8) == 0) {
          mode = @"password";
        } else if (strncmp(line, "blank", 5) == 0) {
          mode = @"blank";
        }
        if (strncmp(line, "quit", 4) == 0) {
          dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
          return;
        }
        dispatch_sync(dispatch_get_main_queue(), ^{ show(mode); });
      }
    });
    dispatch_async(dispatch_get_main_queue(), ^{ show(@"caret"); });
    [NSApp run];
  }
  return 0;
}
