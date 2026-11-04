#import "shell/menu_bar.h"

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
