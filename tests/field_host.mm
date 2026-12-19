#import <Cocoa/Cocoa.h>

#include <stdio.h>
#include <string.h>

static NSWindow* g_window = nil;
static NSTextView* g_view = nil;
static NSSecureTextField* g_secure = nil;
static NSButton* g_button = nil;

// Um campo que só recebe texto pelo Cmd+V, como um campo web cujo valor a acessibilidade não escreve.
// No modo lento a leitura da área de transferência espera 120 ms, como um app que pede a cópia a outro processo.
@interface PasteSink : NSView
@property(nonatomic, copy) NSString* pasted;
@property(nonatomic) BOOL slow;
@end

@implementation PasteSink
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent*)event {
  if ((event.modifierFlags & NSEventModifierFlagCommand) == 0 || ![event.charactersIgnoringModifiers isEqualToString:@"v"]) {
    return [super performKeyEquivalent:event];
  }
  if (self.window.firstResponder != self) {
    return NO;
  }
  void (^read)(void) = ^{
    NSString* text = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
    self.pasted = [self.pasted stringByAppendingString:text ?: @""];
  };
  if (self.slow) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), read);
  } else {
    read();
  }
  return YES;
}
@end

static PasteSink* g_sink = nil;

static void show(NSString* mode) {
  if ([mode isEqualToString:@"foco"]) {
    [NSApp activateIgnoringOtherApps:YES];
    [g_window makeKeyAndOrderFront:nil];
    [g_window makeFirstResponder:g_view];
    printf("READY %d\n", getpid());
    fflush(stdout);
    return;
  }
  if ([mode isEqualToString:@"colagem"] || [mode isEqualToString:@"colagem-lenta"]) {
    g_sink.pasted = @"";
    g_sink.slow = [mode isEqualToString:@"colagem-lenta"];
    [NSApp activateIgnoringOtherApps:YES];
    [g_window makeKeyAndOrderFront:nil];
    [g_window makeFirstResponder:g_sink];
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
    g_sink = [[PasteSink alloc] initWithFrame:NSMakeRect(310, 8, 40, 24)];
    g_sink.pasted = @"";
    [g_view addSubview:g_sink];
    const NSTimeInterval life = (argc > 1 && strcmp(argv[1], "longo") == 0) ? 900 : 180;
    [NSTimer scheduledTimerWithTimeInterval:life repeats:NO block:^(NSTimer*) { [NSApp terminate:nil]; }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
      char line[64];
      while (fgets(line, sizeof line, stdin) != nullptr) {
        if (strncmp(line, "valor", 5) == 0) {
          dispatch_sync(dispatch_get_main_queue(), ^{
            printf("VALOR %s\n", g_sink.pasted.UTF8String);
            fflush(stdout);
          });
          continue;
        }
        NSString* mode = @"caret";
        if (strncmp(line, "colagem-lenta", 13) == 0) {
          mode = @"colagem-lenta";
        } else if (strncmp(line, "colagem", 7) == 0) {
          mode = @"colagem";
        } else if (strncmp(line, "selection", 9) == 0) {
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
