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

// O item da barra: ocioso, com o painel aberto, ou preto com as barras no sinal durante a tomada.
typedef NS_ENUM(NSInteger, FalaMarkLook) {
  FalaMarkIdle = 0,
  FalaMarkOpen = 1,
  FalaMarkTake = 2,
};

@interface FalaStatusMarkView : NSView
@property (nonatomic) FalaMarkLook look;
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
