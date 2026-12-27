"""Build a text-only locale overlay from a local Cubism installation."""

import hashlib
import json
import re
import tempfile
from collections import Counter
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ENTRY = re.compile(r"([A-Z0-9]+-\d+)=(.*)")
RESOURCE = re.compile(
    r"res/i18n/(?:I18N_(?:core3|cubism3)|cubism21/I18N_cn_(?:cubism_proto|lib_[a-z]+))\.txt"
)
FORMAT = (
    r"""\\(?:[nrt\\]|u[0-9a-fA-F]{4})|</?[\w:-]+(?:\s[^<>]*)?\s*/?>|"""
    r"""&(?:\w+|#\d+);|%(?:\d+\$)?[-#+ 0,(<]*\d*(?:\.\d+)?(?:[tT][A-Za-z]|[bBhHsScCdoxXeEfgGaAn%])|"""
    r"""\{\d+(?:,[^{}]+)?\}|\$\{[^{}]+\}|https?://[^\s<>]+"""
)
FORMATTING = re.compile(FORMAT)
PROTECTED = re.compile(
    "(" + FORMAT +
    r"""|\*?\.(?:cmo3?|can3?|moc3?|model3\.json|motion3\.json|physics3\.json|exp3\.json|psd|png|jpg|wav|mp3|csv|json|gif|webp|mov|mp4|txt)\b"""
    r"""|\b(?:ArtMesh(?:es)?|ArtPaths?|Blend\s+Shapes?|Motion[\s-]?Sync|Skinning|MOC3|Model3|Cubism|Live2D|OpenGL|Direct3D|PRO|FREE|SDK|API|ID|PSD|CSV|JSON|GIF|PNG|JPEG|WAV|MP3|Adobe|Photoshop)\b"""
    r"""|\b(?:Ctrl|Alt|Shift|Enter|Escape|Tab|Space)\b)""",
    re.IGNORECASE,
)
SOURCE_ONLY = re.compile(
    r"翻訳しない|DO NOT TRANSLATE|\[debug\]|^Test[\[(]|^##|"
    r"[\u3040-\u30ff\u3400-\u9fff]|copyright|©", re.IGNORECASE
)
CYRILLIC = re.compile(r"[А-Яа-яЁё]")
NUMBERS = re.compile(r"(?<!\w)\d+(?:[.,]\d+)?")
MNEMONIC = re.compile(r"\s*(?:\([A-Z]\)|\[[A-Z0-9]+\])$")
TERMS_DIR = Path(__file__).resolve().parent


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def file_digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def read_json(path, default):
    return json.loads(path.read_text(encoding="utf-8-sig")) if path.is_file() else default


def write_json(path, document):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as file:
        temporary = Path(file.name)
        json.dump(document, file, ensure_ascii=False, indent=2, sort_keys=True)
        file.write("\n")
    try:
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def glossary():
    result = {}
    for line in (TERMS_DIR / "glossary.tsv").read_text(encoding="utf-8-sig").splitlines():
        if line.strip():
            source, russian = line.split("\t", 1)
            result[source.casefold()] = russian
    return result


def contextual_terms():
    rules = {}
    for line in (TERMS_DIR / "context.tsv").read_text(encoding="utf-8-sig").splitlines():
        if line and not line.startswith("#"):
            key, source, target = line.split("\t")
            rules[key, source] = target or source
    return rules


def bundles(jar):
    with ZipFile(jar) as archive:
        return {
            name: archive.read(name).decode("utf-8-sig")
            for name in archive.namelist()
            if RESOURCE.fullmatch(name)
        }


def rows(resources):
    for name, content in resources.items():
        occurrences = Counter()
        for line in content.split("\n"):
            match = ENTRY.fullmatch(line.rstrip("\r"))
            if not match:
                yield name, line, None, None
                continue
            key, value = match.groups()
            occurrences[key] += 1
            yield name, line, f"{name}:{key}:{occurrences[key]}", value


def bounded_text(text):
    left = len(text) - len(text.lstrip())
    right = len(text.rstrip())
    return text[:left], text.strip(), text[right:] if right > left else ""


def preserves_format(source, target):
    return (
        "\r" not in target
        and "\n" not in target
        and FORMATTING.findall(source) == FORMATTING.findall(target)
        and all(source.count(mark) == target.count(mark) for mark in ("[", "]", "(", ")"))
    )


def trackable(text):
    return re.search(r"[A-Za-z]", text) and not SOURCE_ONLY.search(text)


def parts(text):
    mnemonic = MNEMONIC.search(text)
    main = text[:mnemonic.start()] if mnemonic else text
    return PROTECTED.split(main), mnemonic[0] if mnemonic else ""


def segment_is_english(text):
    return trackable(text) and not re.fullmatch(r"[\dA-Z_./ |+-]+", text)


def normalize(text):
    options = {
        r"\bkeyforms\b": "key shapes",
        r"\bkeyform\b": "key shape",
        r"\bdeform paths?\b": "deformation path",
        r"\bdraw order\b": "rendering order",
        r"\bpalette\b": "panel",
    }
    for pattern, replacement in options.items():
        text = re.sub(pattern, replacement, text, flags=re.IGNORECASE)
    return text


def model_translate(model, source_segments, segment_cache):
    if not source_segments:
        return
    import ctranslate2
    import sentencepiece

    tokenizer = sentencepiece.SentencePieceProcessor(model_file=str(model / "source.spm"))
    decoder = sentencepiece.SentencePieceProcessor(model_file=str(model / "target.spm"))
    translator = ctranslate2.Translator(
        str(model), device="cpu", compute_type="int8", inter_threads=3, intra_threads=2
    )
    for offset in range(0, len(source_segments), 128):
        current = source_segments[offset:offset + 128]
        encoded = [
            [">>rus<<", *tokenizer.encode(normalize(text), out_type=str), "</s>"]
            for text in current
        ]
        decoded = translator.translate_batch(
            encoded, batch_type="tokens", max_batch_size=640, beam_size=1,
            max_decoding_length=min(300, max(36, max(map(len, encoded)) * 2))
        )
        for text, result in zip(current, decoded):
            segment_cache[digest(text)] = decoder.decode(result.hypotheses[0])


def machine_draft(source, terms, cache):
    tokens, mnemonic = parts(source)
    for index in range(0, len(tokens), 2):
        before, text, after = bounded_text(tokens[index])
        proposed = terms.get(text.casefold(), cache.get(digest(text), "")).strip()
        if (
            proposed and CYRILLIC.search(proposed) and "⁇" not in proposed
            and "<unk>" not in proposed
            and not re.search(r"\((?:англ|sic)\.\)", proposed)
            and preserves_format(text, proposed)
            and NUMBERS.findall(text) == NUMBERS.findall(proposed)
        ):
            tokens[index] = before + proposed + after
    return "".join(tokens) + mnemonic


def require_resources(resources):
    required = {"res/i18n/I18N_core3.txt", "res/i18n/I18N_cubism3.txt"}
    if not required.issubset(resources):
        raise ValueError("В выбранной версии не найдены текстовые ресурсы Cubism.")


def synchronize(jar, memory_path, queue_path=None, model=None, seed_overlay=None, reviews=None):
    resources = bundles(jar)
    require_resources(resources)
    memory = read_json(memory_path, {"schema": 1, "entries": {}, "segments": {}})
    if memory.get("schema") != 1:
        raise ValueError("Версия формата памяти перевода не поддерживается.")
    previous = memory["entries"]
    segments = memory["segments"]
    reviewed = read_json(reviews, {}) if reviews else {}
    seed = (
        {key: value for _, _, key, value in rows(bundles(seed_overlay)) if key}
        if seed_overlay else {}
    )
    entries = [(key, value) for _, _, key, value in rows(resources) if key and trackable(value)]
    terms = glossary()
    context = contextual_terms()
    missing = set()
    for key, source in entries:
        source_hash = digest(source)
        if (
            (key.split(":")[1], source.strip()) in context or source.strip().casefold() in terms
            or previous.get(key, {}).get("source_hash") == source_hash
        ):
            continue
        if (key in seed and seed[key] != source) or (
            key in reviewed and reviewed[key].get("source_hash") == source_hash
            and reviewed[key].get("target", "").strip()
        ):
            continue
        tokens, _ = parts(source)
        for token in tokens[::2]:
            text = token.strip()
            if segment_is_english(text) and text.casefold() not in terms and digest(text) not in segments:
                missing.add(text)
    if model:
        model_translate(model, sorted(missing, key=lambda text: (len(text), text)), segments)

    pending = {}
    for key, source in entries:
        fingerprint = digest(source)
        old = previous.get(key, {})
        review = reviewed.get(key, {})
        contextual = context.get((key.split(":")[1], source.strip()))
        translated = terms.get(source.strip().casefold())
        if key in reviewed and review.get("source_hash") == fingerprint and review.get("target", "").strip():
            target, origin = review["target"], "reviewed"
            if not preserves_format(source, target):
                raise ValueError(f"В проверенном переводе нарушен формат строки {key}.")
        elif contextual is not None:
            left, _, right = bounded_text(source)
            target, origin = left + contextual + right, "context"
        elif key in seed and seed[key] != source and preserves_format(source, seed[key]):
            target, origin = seed[key], "imported"
        elif old.get("source_hash") == fingerprint and old.get("origin") in {"reviewed", "imported"}:
            target, origin = old["target"], old["origin"]
        elif translated is not None:
            left, _, right = bounded_text(source)
            target, origin = left + translated + right, "glossary"
        elif old.get("source_hash") == fingerprint and old.get("origin") != "source":
            target, origin = old["target"], old["origin"]
        else:
            target = machine_draft(source, terms, segments)
            origin = "machine" if target != source else "source"
        if not preserves_format(source, target):
            target, origin = source, "source"
        if old.get("source_hash") != fingerprint and origin in {"machine", "source"}:
            pending[key] = {"source_hash": fingerprint, "source": source, "draft": target, "target": ""}
        previous[key] = {"source_hash": fingerprint, "target": target, "origin": origin}

    write_json(memory_path, memory)
    active = {key for key, _ in entries}
    if queue_path:
        old_queue = read_json(queue_path, {})
        for key, item in old_queue.items():
            current = previous.get(key, {})
            if (
                key not in pending and current.get("source_hash") == item["source_hash"]
                and current.get("origin") in {"machine", "source"}
                and key in active
            ):
                pending[key] = item
        write_json(queue_path, pending)
    summary = Counter(previous[key]["origin"] for key in active)
    return previous, summary


def build_overlay(jar, memory, output):
    resources = bundles(jar)
    require_resources(resources)
    result = {name: [] for name in resources}
    for name, line, key, source in rows(resources):
        translation = memory.get(key, {})
        if key and translation.get("source_hash") == digest(source) and trackable(source):
            target = translation["target"]
            if preserves_format(source, target):
                line = line.split("=", 1)[0] + "=" + target + ("\r" if line.endswith("\r") else "")
        result[name].append(line)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as file:
        temporary = Path(file.name)
    try:
        with ZipFile(temporary, "w", compression=ZIP_DEFLATED) as overlay:
            for name, lines in result.items():
                overlay.writestr(name, "\n".join(lines).encode("utf-8"))
        with ZipFile(temporary) as overlay:
            if overlay.testzip() is not None or set(overlay.namelist()) != set(resources):
                raise ValueError("Проверка языкового архива не пройдена.")
        temporary.replace(output)
    finally:
        temporary.unlink(missing_ok=True)
