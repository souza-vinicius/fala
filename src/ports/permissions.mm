#import "ports/permissions.hpp"

#import <AVFoundation/AVFoundation.h>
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

}  // namespace fala
