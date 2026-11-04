#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

@interface FalaMenuBar : NSObject <NSMenuDelegate>
- (instancetype)initWithItem:(NSStatusItem*)item;
- (void)applyPicture:(const fala::Picture&)picture target:(id)target;
@property (nonatomic, copy) void (^onOpen)(void);
@end
