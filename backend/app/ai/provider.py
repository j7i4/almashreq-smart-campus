"""مزودات الذكاء الاصطناعي القابلة للتبديل عبر البيئة.

- ``gemini``: عند ضبط ``GEMINI_API_KEY`` في البيئة (embeddings + توليد عبر
  واجهة Gemini REST مباشرة، بلا حزمة إضافية وبلا مفتاح داخل الكود).
- ``local``: وضع تطوير/اختبار حتمي بلا مفتاح: embeddings تجزئة (hashing)
  معجمية، وإجابات/تلخيص/أسئلة استخراجية من نص المقاطع نفسها.
  **ليس بجودة نموذج إنتاجي** — موثق في README وواجهة /ai/status.
- ``auto`` (الافتراضي): Gemini إن وُجد المفتاح، وإلا المحلي.
"""
import hashlib
import json
import math
import re
import urllib.error
import urllib.request
from collections import Counter

from ..config import Settings
from .textutil import sentences, tokens


class ProviderUnavailable(RuntimeError):
    """المزود المطلوب غير مهيأ (مثلاً AI_PROVIDER=gemini بلا مفتاح)."""


class ProviderError(RuntimeError):
    """فشل نداء المزود الخارجي."""


class LocalProvider:
    """مزود محلي حتمي للاختبار والتطوير — لا يدّعي جودة نموذج لغوي."""

    name = "local"
    model = "local-hashing-v1"
    dim = 256

    def embed_texts(self, texts: list[str]) -> list[list[float]]:
        return [self._embed(t) for t in texts]

    def _embed(self, text: str) -> list[float]:
        vec = [0.0] * self.dim
        counts = Counter(tokens(text))
        # أزواج كلمات متجاورة تلتقط عبارات قصيرة وتقوّي الاسترجاع المعجمي.
        toks = tokens(text)
        grams = list(counts.items()) + [
            (f"{a} {b}", 1) for a, b in zip(toks, toks[1:])
        ]
        for gram, count in grams:
            digest = hashlib.sha256(gram.encode("utf-8")).digest()
            idx = int.from_bytes(digest[:4], "big") % self.dim
            sign = 1.0 if digest[4] % 2 == 0 else -1.0
            vec[idx] += sign * (1.0 + math.log(count))
        norm = math.sqrt(sum(v * v for v in vec)) or 1.0
        return [v / norm for v in vec]

    def answer(self, question: str, contexts: list[dict]) -> str:
        """إجابة استخراجية: جمل من المقاطع الأكثر صلة مع أرقام الاستشهاد."""
        q_terms = set(tokens(question))
        picked: list[tuple[float, int, str]] = []
        for i, ctx in enumerate(contexts, start=1):
            for sent in sentences(ctx["content"]):
                overlap = len(q_terms & set(tokens(sent)))
                if overlap:
                    picked.append((overlap + ctx.get("score", 0), i, sent))
        picked.sort(key=lambda x: -x[0])
        chosen, seen = [], set()
        for _, idx, sent in picked:
            key = sent[:80]
            if key in seen:
                continue
            seen.add(key)
            chosen.append(f"{sent} [{idx}]")
            if len(chosen) >= 4:
                break
        if not chosen:
            return "لا توجد في الملفات المتاحة لك معلومات كافية للإجابة عن هذا السؤال."
        return (
            "بحسب ملفات المحاضرات المتاحة لك (وضع محلي استخراجي):\n"
            + "\n".join(f"- {c}" for c in chosen)
        )

    def summarize(self, chunks: list[dict]) -> str:
        all_sentences: list[tuple[int, int, str]] = []
        freq: Counter = Counter()
        per_chunk = []
        for order, chunk in enumerate(chunks):
            sents = sentences(chunk["content"])
            per_chunk.append(sents)
            for sent in sents:
                freq.update(set(tokens(sent)))
        for order, sents in enumerate(per_chunk):
            for sent in sents:
                score = sum(freq[t] for t in set(tokens(sent)))
                all_sentences.append((score, order, sent))
        all_sentences.sort(key=lambda x: -x[0])
        chosen, seen = [], set()
        for _, order, sent in all_sentences:
            if sent[:80] in seen:
                continue
            seen.add(sent[:80])
            page = chunks[order].get("page_number")
            suffix = f" (صفحة {page})" if page else ""
            chosen.append((order, f"- {sent}{suffix}"))
            if len(chosen) >= 8:
                break
        if not chosen:
            return "تعذّر استخراج ملخص من هذا الملف."
        chosen.sort(key=lambda x: x[0])
        return "ملخص استخراجي من نص الملف:\n" + "\n".join(c for _, c in chosen)

    def quiz(self, chunks: list[dict], count: int) -> list[dict]:
        """أسئلة إكمال فراغ حتمية من جمل الملف، مع مشتتات من كلماته."""
        candidates: list[tuple[str, str, dict]] = []
        all_keywords: list[str] = []
        for chunk in chunks:
            for sent in sentences(chunk["content"]):
                words = [w.strip(".؟?") for w in re.findall(r"[^\s،؛:()«»\"']+", sent)
                         if len(w) >= 4 and tokens(w)]
                if len(words) < 4:
                    continue
                for word in words:
                    if word not in all_keywords:
                        all_keywords.append(word)
                keyword = max(words, key=len)
                candidates.append((sent, keyword, chunk))
        questions = []
        seen_sent = set()
        for sent, keyword, chunk in candidates:
            if sent[:80] in seen_sent or keyword not in sent:
                continue
            seen_sent.add(sent[:80])
            distractors = [k for k in all_keywords if k != keyword][:3]
            if len(distractors) < 3:
                continue
            # ترتيب حتمي يعتمد على تجزئة الجملة حتى لا تكون الإجابة دائماً أولاً.
            options = distractors + [keyword]
            shift = int(hashlib.sha256(sent.encode()).hexdigest()[:2], 16) % 4
            options = options[shift:] + options[:shift]
            questions.append({
                "question": "أكمل الفراغ: " + sent.replace(keyword, "____", 1),
                "options": options,
                "answer_index": options.index(keyword),
                "explanation": sent,
                "page_number": chunk.get("page_number"),
            })
            if len(questions) >= count:
                break
        return questions


class GeminiProvider:
    """Gemini عبر REST. المفتاح من البيئة فقط، ولا يُسجَّل ولا يُعاد للعميل."""

    name = "gemini"
    _base = "https://generativelanguage.googleapis.com/v1beta"

    def __init__(self, settings: Settings):
        if not settings.gemini_api_key:
            raise ProviderUnavailable(
                "AI_PROVIDER=gemini لكن GEMINI_API_KEY غير مضبوط في البيئة")
        self._key = settings.gemini_api_key
        self.embed_model = settings.gemini_embed_model
        self.chat_model = settings.gemini_chat_model
        self.model = f"{self.embed_model}+{self.chat_model}"

    def _post(self, path: str, payload: dict) -> dict:
        request = urllib.request.Request(
            f"{self._base}/{path}",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json", "x-goog-api-key": self._key},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            raise ProviderError(f"رفض مزود Gemini الطلب (HTTP {exc.code})") from exc
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
            raise ProviderError("تعذّر الوصول إلى مزود Gemini") from exc

    def embed_texts(self, texts: list[str]) -> list[list[float]]:
        out: list[list[float]] = []
        for i in range(0, len(texts), 50):
            batch = texts[i:i + 50]
            data = self._post(
                f"models/{self.embed_model}:batchEmbedContents",
                {"requests": [
                    {"model": f"models/{self.embed_model}",
                     "content": {"parts": [{"text": t[:8000]}]}}
                    for t in batch
                ]},
            )
            embeddings = data.get("embeddings") or []
            if len(embeddings) != len(batch):
                raise ProviderError("رد embeddings غير مكتمل من Gemini")
            out.extend([list(e.get("values") or []) for e in embeddings])
        if any(not v for v in out):
            raise ProviderError("رد embeddings فارغ من Gemini")
        return out

    def _generate(self, prompt: str) -> str:
        data = self._post(
            f"models/{self.chat_model}:generateContent",
            {"contents": [{"parts": [{"text": prompt}]}],
             "generationConfig": {"temperature": 0.2}},
        )
        try:
            parts = data["candidates"][0]["content"]["parts"]
            text = "".join(p.get("text", "") for p in parts).strip()
        except (KeyError, IndexError, TypeError) as exc:
            raise ProviderError("رد توليد غير مفهوم من Gemini") from exc
        if not text:
            raise ProviderError("رد توليد فارغ من Gemini")
        return text

    def answer(self, question: str, contexts: list[dict]) -> str:
        blocks = "\n\n".join(
            f"[{i}] (ملف: {c['title']}"
            + (f"، صفحة {c['page_number']}" if c.get("page_number") else "")
            + f")\n{c['content']}"
            for i, c in enumerate(contexts, start=1)
        )
        return self._generate(
            "أنت مساعد أكاديمي لطلبة كلية هندسة تقنيات الذكاء الاصطناعي. "
            "أجب بالعربية اعتماداً فقط على المقاطع التالية، واذكر رقم الاستشهاد "
            "مثل [1] بعد كل معلومة. إن لم تكفِ المقاطع فقل صراحة إن المعلومات "
            f"غير متوفرة في الملفات المتاحة.\n\nالمقاطع:\n{blocks}\n\nالسؤال: {question}"
        )

    def summarize(self, chunks: list[dict]) -> str:
        text = "\n\n".join(c["content"] for c in chunks)[:60000]
        return self._generate(
            "لخّص محاضرة الجامعة التالية بالعربية في نقاط منظمة: الأهداف، "
            "المفاهيم الأساسية، وأهم ما يجب مراجعته. لا تضف معلومات خارج النص.\n\n"
            + text
        )

    def quiz(self, chunks: list[dict], count: int) -> list[dict]:
        text = "\n\n".join(c["content"] for c in chunks)[:60000]
        raw = self._generate(
            f"ولّد {count} أسئلة اختيار من متعدد بالعربية من نص المحاضرة التالي فقط. "
            "أعد JSON فقط بصيغة قائمة عناصر: "
            '{"question": "...", "options": ["أ","ب","ج","د"], '
            '"answer_index": 0, "explanation": "..."}'
            f"\n\nالنص:\n{text}"
        )
        match = re.search(r"\[.*\]", raw, re.S)
        if not match:
            raise ProviderError("تعذّر تحليل أسئلة Gemini")
        try:
            items = json.loads(match.group(0))
        except json.JSONDecodeError as exc:
            raise ProviderError("تعذّر تحليل أسئلة Gemini") from exc
        questions = []
        for item in items[:count]:
            options = [str(o) for o in item.get("options", [])][:4]
            answer = item.get("answer_index")
            if len(options) < 2 or not isinstance(answer, int) or not 0 <= answer < len(options):
                continue
            questions.append({
                "question": str(item.get("question", "")),
                "options": options,
                "answer_index": answer,
                "explanation": str(item.get("explanation", "")),
                "page_number": None,
            })
        if not questions:
            raise ProviderError("لم يُرجع Gemini أسئلة صالحة")
        return questions


def get_provider(settings: Settings):
    if settings.ai_provider == "local":
        return LocalProvider()
    if settings.ai_provider == "gemini":
        return GeminiProvider(settings)
    # auto
    if settings.gemini_api_key:
        return GeminiProvider(settings)
    return LocalProvider()


def provider_status(settings: Settings) -> dict:
    try:
        provider = get_provider(settings)
    except ProviderUnavailable as exc:
        return {"available": False, "provider": settings.ai_provider,
                "model": None, "mode": "unavailable", "message": str(exc)}
    local = provider.name == "local"
    return {
        "available": True,
        "provider": provider.name,
        "model": provider.model,
        "mode": "local-extractive" if local else "gemini",
        "message": (
            "وضع محلي استخراجي للتطوير والاختبار بلا مفتاح API؛ "
            "ليس بجودة نموذج إنتاجي. اضبط GEMINI_API_KEY في بيئة السيرفر لتفعيل Gemini."
            if local else "Gemini مفعّل من بيئة السيرفر."
        ),
    }
