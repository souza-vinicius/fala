#!/usr/bin/env python3
"""Resume os resultados de proof/comparar/resultado por voz."""

import json
import pathlib
import statistics

HERE = pathlib.Path(__file__).resolve().parent


def wer(rows):
    rows = [r for r in rows if r["palavras"]]
    return 100 * sum(r["erros"] for r in rows) / sum(r["palavras"] for r in rows)


print("modelo   Luciana  sem número  Reed    curtas (mediana)  teto      RSS máximo")
for label in ("e4b", "whisper", "voxtral"):
    path = HERE / "resultado" / f"{label}.json"
    if not path.exists():
        continue
    data = json.loads(path.read_text())
    rows = data["linhas"]
    luciana = [r for r in rows if r["voz"] == "luciana"]
    sem_numero = [r for r in luciana if not r["id"].startswith("orcamento")]
    reed = [r for r in rows if r["voz"] == "reed"]
    curtas = [r["ms"] for r in luciana if r["palavras"] and r["id"] != "teto"]
    teto = next(r["ms"] for r in rows if r["id"] == "teto")
    rss = data.get("rss_max_bytes", 0) / 1e9
    print(f"{label:8} {wer(luciana):5.1f}%   {wer(sem_numero):5.1f}%     {wer(reed):5.1f}%  "
          f"{statistics.median(curtas):6.0f} ms         {teto:5} ms  {rss:4.1f} GB")
