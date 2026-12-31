#!/usr/bin/env python3
"""Resume os resultados de proof/comparar/resultado por voz. Com voz, os de proof/comparar/voz/resultado."""

import json
import pathlib
import statistics
import sys

HERE = pathlib.Path(__file__).resolve().parent
VOZ = sys.argv[1:] == ["voz"]
RESULTADO = HERE / "voz" / "resultado" if VOZ else HERE / "resultado"


def wer(rows):
    rows = [r for r in rows if r["palavras"]]
    return 100 * sum(r["erros"] for r in rows) / sum(r["palavras"] for r in rows)


print("modelo   erro    mediana   RSS máximo" if VOZ else
      "modelo   Luciana  sem número  Reed    curtas (mediana)  teto      RSS máximo")
for label in ("e4b", "whisper", "voxtral", "tinyasr"):
    path = RESULTADO / f"{label}.json"
    if not path.exists():
        continue
    data = json.loads(path.read_text())
    rows = data["linhas"]
    rss = data.get("rss_max_bytes", 0) / 1e9
    if VOZ:
        print(f"{label:8} {wer(rows):5.1f}%  {statistics.median(r['ms'] for r in rows):5.0f} ms  {rss:5.2f} GB")
        continue
    luciana = [r for r in rows if r["voz"] == "luciana"]
    sem_numero = [r for r in luciana if not r["id"].startswith("orcamento")]
    reed = [r for r in rows if r["voz"] == "reed"]
    curtas = [r["ms"] for r in luciana if r["palavras"] and r["id"] != "teto"]
    teto = next(r["ms"] for r in rows if r["id"] == "teto")
    print(f"{label:8} {wer(luciana):5.1f}%   {wer(sem_numero):5.1f}%     {wer(reed):5.1f}%  "
          f"{statistics.median(curtas):6.0f} ms         {teto:5} ms  {rss:4.1f} GB")
