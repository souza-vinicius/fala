#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

@interface FalaTrayView : NSView
@property (nonatomic, copy) void (^onCopy)(uint64_t ident);
@property (nonatomic, copy) void (^onDelete)(uint64_t ident);
@property (nonatomic, copy) void (^onUndo)(void);
@property (nonatomic, copy) void (^onShortcut)(void);
@property (nonatomic, copy) void (^onClose)(void);
- (void)setTray:(const fala::TrayView&)tray;
- (NSSize)fittedSize;
@end
