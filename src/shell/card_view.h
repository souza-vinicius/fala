#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

// O cartão desenha só o que o `Picture` traz. A janela de papel (download e
// permissões) é outra vista, para o cartão poder ser renderizado sozinho.

@interface FalaCardView : NSView
@property (nonatomic) BOOL animates;
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onCola)(uint64_t ident);
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end

@interface FalaGateView : NSView
@property (nonatomic, copy) void (^onPull)(void);
@property (nonatomic, copy) void (^onLine)(fala::Blocker blocker);
@property (nonatomic, copy) void (^onClose)(void);
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
- (BOOL)showsGate;
@end

@interface FalaHudView : NSView
@property (nonatomic) BOOL animates;
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end
