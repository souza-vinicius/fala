#pragma once

// A ordem é a da fase. O nome do arquivo é o estado, com espaço e acento.

inline const char* const kEstados[] = {
    "ocioso",
    "download em curso",
    "download falhou",
    "permissões",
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
    "bandeja com recortes",
    "bandeja vazia",
};

inline constexpr int kEstadoCount = sizeof(kEstados) / sizeof(kEstados[0]);
