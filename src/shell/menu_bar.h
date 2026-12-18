#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

@interface FalaMenuPanelView : NSView
@property (nonatomic, copy) void (^onListen)(void);
@property (nonatomic, copy) void (^onPaste)(void);
@property (nonatomic, copy) void (^onTray)(void);
@property (nonatomic, copy) void (^onClose)(void);
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end

@interface FalaStatusMarkView : NSView
- (NSSize)fittedSize;
@end

@interface FalaDockIconView : NSView
- (NSSize)fittedSize;
@end

@interface FalaMenuBar : NSObject <NSMenuDelegate>
- (instancetype)initWithItem:(NSStatusItem*)item;
- (void)applyPicture:(const fala::Picture&)picture target:(id)target;
@property (nonatomic, copy) void (^onOpen)(void);
@end
