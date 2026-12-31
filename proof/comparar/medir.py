#!/usr/bin/env python3
"""Mede um modelo de fala já carregado no corpus: texto, tempo e erro por palavra.

Uso: python3 -I medir.py <gemma|voxtral|whisper> <porta> <rotulo> [voz]
     python3 -I medir.py tinyasr <pasta com o programa e os pesos> <rotulo> [voz]

O corpus é a fala de proof/corpus (curto-deploy, curto-review, teto e vazio) mais as frases
de ditado de proof/comparar/corpus. Com voz, o corpus é só o de proof/comparar/voz, que
o git ignora, e o resultado também fica lá. Cada clipe roda duas vezes e vale a mais rápida.
O tempo vai do envio do áudio até o texto, com o modelo já carregado, como no app.
"""

import base64
import json
import pathlib
import re
import resource
import subprocess
import sys
import time
import unicodedata
import urllib.request
import uuid

HERE = pathlib.Path(__file__).resolve().parent
PROOF = HERE.parent
# O mesmo prompt de src/ports/speech.cpp.
PROMPT = "Transcribe the following speech segment in Brazilian Portuguese into Brazilian Portuguese text."
# O modo de transcrição do Voxtral. Pelo chat ele responde como assistente.
# O llama-server sorteia o marcador de mídia; rodar.sh fixa LLAMA_MEDIA_MARKER com este valor.
VOXTRAL_PROMPT = "[INST]<__media__>[/INST]lang:pt[TRANSCRIBE]"

kind, port, label = sys.argv[1:4]
VOZ = sys.argv[4:] == ["voz"]
BASE = HERE / "voz" if VOZ else HERE


def post(path, body, content_type):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", body, {"Content-Type": content_type})
    with urllib.request.urlopen(req, timeout=300) as resp:
        return json.load(resp)


def ask_gemma(wav):
    data = base64.b64encode(wav.read_bytes()).decode()
    body = {
        "messages": [{"role": "user", "content": [
            {"type": "input_audio", "input_audio": {"data": data, "format": "wav"}},
            {"type": "text", "text": PROMPT}]}],
        "temperature": 0,
        "max_tokens": 512,
        "chat_template_kwargs": {"enable_thinking": False},
    }
    text = post("/v1/chat/completions", json.dumps(body).encode(), "application/json")["choices"][0]["message"]
    text = text.get("content") or ""
    if "<channel|>" in text:
        text = text.rsplit("<channel|>", 1)[1]
    return re.sub(r"<[^>\n]{1,80}>", "", text)


def ask_voxtral(wav):
    data = base64.b64encode(wav.read_bytes()).decode()
    body = {"prompt": {"prompt_string": VOXTRAL_PROMPT, "multimodal_data": [data]}, "temperature": 0, "n_predict": 512}
    return post("/completion", json.dumps(body).encode(), "application/json")["content"]


def ask_whisper(wav):
    mark = uuid.uuid4().hex
    parts = [f'--{mark}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode()
             for k, v in (("language", "pt"), ("temperature", "0"), ("response_format", "json"))]
    parts.append(f'--{mark}\r\nContent-Disposition: form-data; name="file"; filename="a.wav"\r\n'
                 "Content-Type: audio/wav\r\n\r\n".encode() + wav.read_bytes() + b"\r\n")
    parts.append(f"--{mark}--\r\n".encode())
    return post("/inference", b"".join(parts), f"multipart/form-data; boundary={mark}")["text"]


class TinyAsr:
    """O TinyASR não tem servidor. O programa fica aberto e recebe um caminho por linha."""

    def __init__(self, folder):
        folder = pathlib.Path(folder)
        self.proc = subprocess.Popen(
            [folder / "tinyasr", folder / "en-es-it-pt.tzf", folder / "silero_vad.onnx"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8")
        if self.proc.stdout.readline().strip() != "pronto":
            sys.exit("o TinyASR não carregou")

    def ask(self, wav):
        self.proc.stdin.write(f"{wav}\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            sys.exit(f"o TinyASR parou em {wav}")
        return " ".join(word["text"] for piece in json.loads(line) for word in piece)

    def close(self):
        """Encerra o programa e devolve o residente máximo em bytes."""
        self.proc.stdin.close()
        self.proc.wait()
        rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
        return rss if sys.platform == "darwin" else rss * 1024


def words(text):
    text = unicodedata.normalize("NFC", text).casefold().replace("-", "")
    return re.findall(r"\w+", text)


def errors(ref, hyp):
    r, h = words(ref), words(hyp)
    row = list(range(len(h) + 1))
    for i in range(1, len(r) + 1):
        prev, row[0] = row[0], i
        for j in range(1, len(h) + 1):
            cur = min(row[j] + 1, row[j - 1] + 1, prev + (r[i - 1] != h[j - 1]))
            prev, row[j] = row[j], cur
    return row[len(h)]


def clips():
    if VOZ:
        for line in (BASE / "falas.tsv").read_text().splitlines()[1:]:
            if line.strip():
                ident, text = line.split("\t", 1)
                yield ident, "voz", text, BASE / f"{ident}.wav"
        return
    for line in (PROOF / "corpus" / "falas.tsv").read_text().splitlines()[1:]:
        ident, _kind, text = line.split("\t", 2)
        yield ident, "luciana", text, PROOF / "corpus" / f"{ident}.wav"
    for line in (HERE / "falas.tsv").read_text().splitlines()[1:]:
        ident, text = line.split("\t", 1)
        for voice in ("luciana", "reed"):
            yield f"{ident}-{voice}", voice, text, HERE / "corpus" / f"{ident}-{voice}.wav"


tiny = TinyAsr(port) if kind == "tinyasr" else None
ask = tiny.ask if tiny else {"gemma": ask_gemma, "voxtral": ask_voxtral, "whisper": ask_whisper}[kind]
ask(PROOF / "corpus" / "curto-deploy.wav")
rows = []
for ident, voice, ref, wav in clips():
    times = []
    for _ in range(2):
        start = time.perf_counter()
        # O app junta as linhas que o Whisper devolve.
        text = " ".join(ask(wav).split())
        times.append(round((time.perf_counter() - start) * 1000))
    rows.append({"id": ident, "voz": voice, "ms": min(times), "erros": errors(ref, text),
                 "palavras": len(words(ref)), "texto": text, "falado": ref})
    print(f"{label:8} {ident:22} {min(times):6} ms  {rows[-1]['erros']:3}/{rows[-1]['palavras']:<3} {text[:100]}",
          flush=True)

data = {"modelo": label, "linhas": rows}
if tiny:
    data["rss_max_bytes"] = tiny.close()
(BASE / "resultado").mkdir(exist_ok=True)
(BASE / "resultado" / f"{label}.json").write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
