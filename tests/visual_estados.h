#pragma once

// A ordem é a da captura. O nome do arquivo é o estado, com espaço e acento.

inline const char* const kEstados[] = {
    "ocioso",
    "download em curso",
    "download falhou",
    "download pronto",
    "permissões",
    "permissões com 1 de 2",
    "senha",
    "ouvindo",
    "ouvindo com o tempo que falta",
    "escrevendo",
    "entregue",
    "guardada",
    "descartada esc",
    "descartada áudio vazio",
    "descartada falha do modelo",
    "recortes no cartão",
    "recortes no cartão com Colado",
    "bandeja com recortes",
    "bandeja vazia",
    "bandeja aviso copiado",
    "bandeja aviso apagado",
    "hud ouvindo",
    "hud escrevendo",
    "hud entregue",
    "hud guardada",
    "hud descartada falha do modelo",
    "hud campo de senha",
    "menu da barra",
    "item da barra",
    "ícone do Dock",
};

inline constexpr int kEstadoCount = sizeof(kEstados) / sizeof(kEstados[0]);
