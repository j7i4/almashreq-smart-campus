"""أدوات نص عربية/إنجليزية مشتركة: تطبيع، تقطيع جمل، وتقسيم مقاطع."""
import re
import unicodedata

_TOKEN_RE = re.compile(r"[0-9a-zA-Z\u0600-\u06FF]+")
_SENTENCE_RE = re.compile(r"[^.!؟?؛\n]+[.!؟?؛]?")

# كلمات توقف عربية/إنجليزية شائعة لا تفيد الاسترجاع الاستخراجي.
STOPWORDS = {
    "في", "من", "إلى", "الى", "على", "عن", "أن", "ان", "إن", "ما", "ماذا",
    "هو", "هي", "مع", "هذا", "هذه", "ذلك", "التي", "الذي", "كان", "يكون",
    "بين", "بعد", "قبل", "عند", "لدى", "غير", "أي", "كل", "كيف", "لماذا",
    "متى", "أين", "هل", "لا", "لم", "لن", "قد", "لقد", "تم", "يتم", "كون",
    "the", "a", "an", "is", "are", "was", "were", "of", "to", "in", "on",
    "and", "or", "for", "with", "what", "how", "why", "when", "where",
}


def normalize(text: str) -> str:
    text = unicodedata.normalize("NFKC", text or "")
    text = text.replace("ـ", "")  # التطويل
    text = re.sub(r"[\u064B-\u0652]", "", text)  # التشكيل
    text = text.replace("إ", "ا").replace("أ", "ا").replace("آ", "ا")
    text = text.replace("ى", "ي").replace("ة", "ه")
    return text.lower()


def tokens(text: str, *, drop_stopwords: bool = True) -> list[str]:
    out = []
    for tok in _TOKEN_RE.findall(normalize(text)):
        if len(tok) < 2:
            continue
        if drop_stopwords and tok in STOPWORDS:
            continue
        out.append(tok)
    return out


def sentences(text: str) -> list[str]:
    cleaned = re.sub(r"\s+", " ", text or "").strip()
    out = []
    for match in _SENTENCE_RE.findall(cleaned):
        sent = match.strip(" -•\t")
        if len(sent) >= 12:
            out.append(sent)
    return out


def chunk_pages(
    pages: list[tuple[int | None, str]],
    *,
    chunk_size: int = 900,
    overlap: int = 150,
    max_chunks: int = 2000,
) -> list[tuple[int | None, str]]:
    """تقسيم صفحات إلى مقاطع متداخلة مع الحفاظ على رقم الصفحة/الشريحة."""
    chunks: list[tuple[int | None, str]] = []
    for page_number, raw in pages:
        text = re.sub(r"[ \t]+", " ", (raw or "")).strip()
        text = re.sub(r"\n{3,}", "\n\n", text)
        if not text:
            continue
        start = 0
        while start < len(text):
            end = min(start + chunk_size, len(text))
            if end < len(text):
                # فضّل القطع عند نهاية جملة/سطر قريبة حتى لا ينكسر المعنى.
                cut = max(text.rfind(". ", start, end), text.rfind("\n", start, end),
                          text.rfind("؟ ", start, end))
                if cut > start + chunk_size // 2:
                    end = cut + 1
            piece = text[start:end].strip()
            if piece:
                chunks.append((page_number, piece))
                if len(chunks) >= max_chunks:
                    return chunks
            if end >= len(text):
                break
            start = max(end - overlap, start + 1)
    return chunks
