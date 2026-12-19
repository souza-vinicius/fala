#pragma once

#import <AppKit/AppKit.h>

#include "fala/types.hpp"

// O cartão desenha só o que o `Picture` traz. A janela de papel (download e
// permissões) é outra vista, para o cartão poder ser renderizado sozinho.
// O desenho segue docs/referencia/sinal.html, estado por estado.

@interface FalaCardView : NSView
@property (nonatomic) BOOL animates;
// O HTML desenha uma lente porque não tem câmera. O app no notch de verdade não desenha.
@property (nonatomic) BOOL showsLens;
// Quanto o notch físico passa dos 32 pt da referência. O teste deixa em zero.
@property (nonatomic) CGFloat contentShift;
// Largura do corpo do cartão ocioso. O app passa a do notch físico com folga para o ponto.
@property (nonatomic) CGFloat idleBodyWidth;
// Recorte cujo botão fica "Colado" por 2,2 s. Zero não marca nenhum.
@property (nonatomic) uint64_t pastedIdent;
// Níveis da voz em Ouvindo, de 0 a 1, do mais antigo ao mais novo. Só vivem na memória.
@property (nonatomic, copy) NSArray<NSNumber*>* levels;
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onCola)(uint64_t ident);
// Recolhido pela seta de subir: o cartão volta ao ocioso, com o estado na faixa esquerda e a seta de
// descer na direita. A tomada segue.
@property (nonatomic) BOOL folded;
@property (nonatomic, copy) void (^onFold)(void);
@property (nonatomic, copy) void (^onUnfold)(void);
// Guardada oferece a cópia: copia põe o recorte na área de transferência, e o botão fica Copiado por 2,2 s.
@property (nonatomic, copy) void (^onCopy)(uint64_t ident);
@property (nonatomic) uint64_t copiedIdent;
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
// O corpo do cartão, sem os ombros. A sombra segue esse contorno.
- (NSRect)bodyRect;
@end

@interface FalaGateView : NSView
@property (nonatomic, copy) void (^onPull)(void);
@property (nonatomic, copy) void (^onLine)(fala::Blocker blocker);
@property (nonatomic, copy) void (^onClose)(void);
// Os dois arquivos do modelo, em bytes. Zero esconde as linhas de tamanho.
@property (nonatomic) uint64_t totalBytes;
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
- (BOOL)showsGate;
@end

@interface FalaHudView : NSView
@property (nonatomic) BOOL animates;
@property (nonatomic, copy) NSArray<NSNumber*>* levels;
@property (nonatomic, copy) void (^onCola)(uint64_t ident);
@property (nonatomic, copy) void (^onRetry)(void);
// A seta de subir no cabeçalho esconde o HUD até a próxima tomada.
@property (nonatomic, copy) void (^onFold)(void);
@property (nonatomic, copy) void (^onCopy)(uint64_t ident);
@property (nonatomic) uint64_t copiedIdent;
- (void)setPicture:(const fala::Picture&)picture;
- (NSSize)fittedSize;
@end
