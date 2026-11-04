#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

// O cartão desenha só o que o `Picture` traz. A janela de papel (download e
// permissões) é outra vista, para o cartão poder ser renderizado sozinho.

@interface FalaCardView : NSView
@property (nonatomic) BOOL animates;
// O HTML desenha uma lente porque não tem câmera. O app no notch de verdade não desenha.
@property (nonatomic) BOOL showsLens;
// Quanto o notch físico passa dos 28 pt do protótipo. O teste deixa em zero.
@property (nonatomic) CGFloat contentShift;
// Recorte cujo botão fica "Colado" por 2,2 s. Zero não marca nenhum.
@property (nonatomic) uint64_t pastedIdent;
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onCola)(uint64_t ident);
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end

@interface FalaGateView : NSView
@property (nonatomic, copy) void (^onPull)(void);
@property (nonatomic, copy) void (^onLine)(fala::Blocker blocker);
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, copy) void (^onReopen)(void);
// A leitura do monitoramento ficou na abertura. O botão só entra nesse caso.
@property (nonatomic) BOOL offersReopen;
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
- (BOOL)showsGate;
@end

@interface FalaHudView : NSView
@property (nonatomic) BOOL animates;
@property (nonatomic, copy) void (^onCola)(uint64_t ident);
@property (nonatomic, copy) void (^onRetry)(void);
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end
