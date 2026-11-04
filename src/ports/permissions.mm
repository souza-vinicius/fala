#import "ports/permissions.hpp"

#import <AVFoundation/AVFoundation.h>
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <IOKit/hidsystem/IOHIDLib.h>

namespace fala {
namespace {

bool microphone_granted() {
  return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusAuthorized;
}

bool accessibility_granted() { return AXIsProcessTrusted(); }

bool input_granted() { return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted; }

}  // namespace

SystemPermissions::SystemPermissions(Key right_option) : right_option_(right_option) {}

std::set<Blocker> SystemPermissions::missing(Source source, Key shortcut) {
  return blockers_for(source, shortcut, right_option_, microphone_granted(), accessibility_granted(),
                      input_granted());
}

Key right_option_key() { return Key{kVK_RightOption}; }

namespace {

void open_pane(NSString* anchor) {
  NSString* url = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:anchor];
  [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}

}  // namespace

bool request_microphone() {
  const AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
  if (status == AVAuthorizationStatusNotDetermined) {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL) {}];
    return false;
  }
  if (status == AVAuthorizationStatusDenied || status == AVAuthorizationStatusRestricted) {
    open_pane(@"Privacy_Microphone");
    return true;
  }
  return false;
}

bool request_accessibility() {
  NSDictionary* options = @{(__bridge NSString*)kAXTrustedCheckOptionPrompt : @YES};
  const BOOL trusted = AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
  if (!trusted) {
    open_pane(@"Privacy_Accessibility");
    return true;
  }
  return false;
}

bool request_input_monitoring() {
  if (!IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)) {
    open_pane(@"Privacy_ListenEvent");
    return true;
  }
  return false;
}

void reveal_permission(Blocker blocker) {
  switch (blocker) {
    case Blocker::microphone:
      open_pane(@"Privacy_Microphone");
      return;
    case Blocker::accessibility:
      open_pane(@"Privacy_Accessibility");
      return;
    case Blocker::input_monitoring:
      open_pane(@"Privacy_ListenEvent");
      return;
    case Blocker::model:
      return;
  }
}

}  // namespace fala
