#import "shell/menu_bar.h"

#import "shell/draw.h"
#import "shell/tokens.h"
#import "surfaces/gate.hpp"
#import "surfaces/notch.hpp"

namespace {

NSString* utf(const char* text) {
  if (text == nullptr || text[0] == '\0') {
    return @"";
  }
  return [NSString stringWithUTF8String:text] ?: @"";
}

NSString* utf(const std::string& text) { return utf(text.c_str()); }

}  // namespace

@implementation FalaMenuBar {
  NSStatusItem* item_;
}

- (instancetype)initWithItem:(NSStatusItem*)item {
  self = [super init];
  if (self != nil) {
    item_ = item;
  }
  return self;
}

- (void)applyPicture:(const fala::Picture&)picture target:(id)target {
  if (item_ == nil) {
    return;
  }
  const auto paint = fala::paint_card(picture);
  NSString* line = paint.lens ? @"Fala!" : utf(paint.line);
  if (line.length == 0) {
    line = @" ";
  }
  item_.button.title = line;
  NSMenu* menu = [[NSMenu alloc] init];
  menu.delegate = self;
  NSMenuItem* control = [[NSMenuItem alloc] initWithTitle:line action:@selector(tap:) keyEquivalent:@""];
  control.target = target;
  [menu addItem:control];
  if (!paint.fits_camera_line) {
    for (const auto& clip : picture.front) {
      NSMenuItem* row = [[NSMenuItem alloc] initWithTitle:utf(clip.text.value()) action:@selector(cola:) keyEquivalent:@""];
      row.target = target;
      row.tag = static_cast<NSInteger>(clip.id);
      [menu addItem:row];
    }
    const auto copy = fala::paint_gate(picture.gate);
    for (std::size_t index = 0; index < copy.lines.size(); ++index) {
      const char* text = copy.lines[index];
      if (text == nullptr || text[0] == '\0') {
        continue;
      }
      NSMenuItem* row = [[NSMenuItem alloc] initWithTitle:utf(text) action:@selector(gateLine:) keyEquivalent:@""];
      row.target = target;
      row.tag = index < copy.blockers.size() ? static_cast<NSInteger>(copy.blockers[index]) : -1;
      [menu addItem:row];
    }
    if (copy.control != nullptr && copy.control[0] != '\0') {
      NSMenuItem* row = [[NSMenuItem alloc] initWithTitle:utf(copy.control) action:@selector(pull:) keyEquivalent:@""];
      row.target = target;
      [menu addItem:row];
    }
  }
  item_.menu = menu;
}

- (void)menuWillOpen:(NSMenu*)menu {
  (void)menu;
  if (self.onOpen != nil) {
    self.onOpen();
  }
}

@end

@implementation FalaMenuPanelView {
  fala::Picture picture_;
}

- (BOOL)isFlipped {
  return YES;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  [self setNeedsDisplay:YES];
}

- (NSSize)fittedSize {
  return NSMakeSize(264, 179);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(self.bounds, 11), fala_ui::Hex(0x1D2023, 0.94));
  FalaDrawText(@"Fala!", 36, 13, FalaFont(13, 400, YES, NO), fala_ui::TitleInk(), 17, 0);
  FalaDrawText(@"Pronto", 36, 30, FalaFont(9.5, 400, NO, NO), [fala_ui::Cream() colorWithAlphaComponent:0.46], 11, 0);
  (void)picture_;
}

@end

@implementation FalaStatusMarkView

- (BOOL)isFlipped {
  return YES;
}

- (NSSize)fittedSize {
  return NSMakeSize(58, 22);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaDrawText(@"f", 5, 4, FalaFont(10.5, 520, YES, NO), fala_ui::Hex(0x1C1A17), 14, 0);
  FalaDrawText(@"Fala!", 25, 4, FalaFont(11.5, 520, NO, NO), [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.9], 13,
               0);
}

@end

@implementation FalaDockIconView

- (BOOL)isFlipped {
  return YES;
}

- (NSSize)fittedSize {
  return NSMakeSize(42, 42);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(self.bounds, 10), fala_ui::Hex(0x1B1815));
  FalaDrawText(@"f", 16, 8, FalaFont(23, 400, YES, NO), fala_ui::Hex(0xF6F0E4), 32, 0);
}

@end
