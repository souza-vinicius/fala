#!/usr/bin/env python3
"""Read native proof logs and compare the speech with the corpus."""

import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CORPUS = ROOT / "corpus" / "falas.tsv"
SAIDA = ROOT / "saida"
MARK = re.compile(r"<[^>\n]{1,80}>")


def words(text):
    text = unicodedata.normalize("NFC", text).casefold()
    text = re.sub(r"[^\w\s]", " ", text, flags=re.UNICODE)
    return [part for part in text.split() if part]


def generation(log_text):
    lines = log_text.splitlines()
    start = 0
    for index, line in enumerate(lines):
        if "mtmd batch encoding done" in line:
            start = index + 1
    body = []
    for line in lines[start:]:
        if re.match(r"\s+\d+\.\d+\s+real\b", line) or "maximum resident set size" in line:
            break
        body.append(line)
    return "\n".join(body).strip()


def speech_of(raw):
    if "<channel|>" in raw:
        return raw.rsplit("<channel|>", 1)[-1].strip()
    return raw.strip()


def resident(log_text):
    for line in log_text.splitlines():
        if "maximum resident set size" in line:
            return line.strip().split()[0]
    return ""


def main():
    expected = {}
    for line in CORPUS.read_text().splitlines()[1:]:
        clip_id, _kind, text = line.split("\t", 2)
        expected[clip_id] = text
    failed = False
    for clip_id, text in expected.items():
        log_path = SAIDA / f"{clip_id}.log"
        if not log_path.exists():
            print(f"{clip_id}\tmissing log")
            failed = True
            continue
        log_text = log_path.read_text()
        raw = generation(log_text)
        speech = speech_of(raw)
        marks = MARK.findall(speech)
        got = words(speech)
        want = words(text)
        if not want:
            status = "medido"
            missing = []
            if marks:
                status = "fail"
                failed = True
        else:
            missing = []
            cursor = 0
            for word in want:
                if word in got[cursor:]:
                    cursor = cursor + got[cursor:].index(word) + 1
                else:
                    missing.append(word)
            status = "ok" if not marks and not missing else "fail"
            if status != "ok":
                failed = True
        print(
            f"{clip_id}\t{status}\tmissing={missing or '-'}\tmarks={marks or '-'}\trss={resident(log_text)}"
        )
        print(speech)
        print("---")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
