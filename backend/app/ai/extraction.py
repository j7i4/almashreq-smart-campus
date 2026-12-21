"""فحص ملفات المحاضرات واستخراج نصها مع أرقام الصفحات/الشرائح حيث أمكن.

الأنواع المدعومة: PDF (pypdf)، DOCX/PPTX (قراءة XML داخل zip بالمكتبة
القياسية)، TXT. الفحص يعتمد على الامتداد + بصمة المحتوى، لا على Content-Type
الذي يرسله العميل.
"""
import io
import re
import zipfile
import xml.etree.ElementTree as ET

ALLOWED_EXTENSIONS = {"pdf", "docx", "pptx", "txt"}
MAX_PAGES = 300
MAX_CHARS = 1_000_000


class ExtractionError(ValueError):
    pass


def validate_content(extension: str, data: bytes) -> None:
    if not data:
        raise ExtractionError("الملف فارغ")
    if extension == "pdf" and not data.startswith(b"%PDF-"):
        raise ExtractionError("محتوى الملف لا يطابق صيغة PDF")
    if extension in ("docx", "pptx"):
        if not data.startswith(b"PK\x03\x04"):
            raise ExtractionError(f"محتوى الملف لا يطابق صيغة {extension.upper()}")
        try:
            with zipfile.ZipFile(io.BytesIO(data)) as zf:
                names = set(zf.namelist())
        except zipfile.BadZipFile as exc:
            raise ExtractionError("ملف مضغوط تالف") from exc
        required = "word/document.xml" if extension == "docx" else "ppt/presentation.xml"
        if required not in names:
            raise ExtractionError(f"محتوى الملف لا يطابق صيغة {extension.upper()}")
    if extension == "txt" and b"\x00" in data:
        raise ExtractionError("محتوى الملف لا يطابق صيغة TXT")


def _xml_text(xml_bytes: bytes) -> str:
    try:
        root = ET.fromstring(xml_bytes)
    except ET.ParseError:
        return ""
    parts = []
    for elem in root.iter():
        if elem.tag.endswith("}t") and elem.text:
            parts.append(elem.text)
        elif elem.tag.endswith("}p"):
            parts.append("\n")
    return re.sub(r"\n{3,}", "\n\n", " ".join(parts)).strip()


def extract_pages(extension: str, data: bytes) -> list[tuple[int | None, str]]:
    """يُرجع قائمة (رقم صفحة/شريحة أو None، نص)."""
    validate_content(extension, data)
    pages: list[tuple[int | None, str]] = []
    if extension == "pdf":
        from pypdf import PdfReader

        try:
            reader = PdfReader(io.BytesIO(data))
            if reader.is_encrypted:
                raise ExtractionError("ملف PDF محمي بكلمة مرور")
            for i, page in enumerate(reader.pages[:MAX_PAGES], start=1):
                pages.append((i, page.extract_text() or ""))
        except ExtractionError:
            raise
        except Exception as exc:
            raise ExtractionError("تعذّرت قراءة ملف PDF") from exc
    elif extension == "docx":
        with zipfile.ZipFile(io.BytesIO(data)) as zf:
            pages = [(None, _xml_text(zf.read("word/document.xml")))]
    elif extension == "pptx":
        with zipfile.ZipFile(io.BytesIO(data)) as zf:
            slides = sorted(
                (n for n in zf.namelist()
                 if re.fullmatch(r"ppt/slides/slide\d+\.xml", n)),
                key=lambda n: int(re.search(r"(\d+)", n).group(1)),
            )[:MAX_PAGES]
            pages = [(i, _xml_text(zf.read(name)))
                     for i, name in enumerate(slides, start=1)]
    elif extension == "txt":
        text = None
        for encoding in ("utf-8-sig", "utf-16", "cp1256"):
            try:
                text = data.decode(encoding)
                break
            except UnicodeDecodeError:
                continue
        if text is None:
            raise ExtractionError("تعذّرت قراءة الملف النصي")
        pages = [(None, text)]
    else:
        raise ExtractionError("نوع ملف غير مدعوم")

    total = sum(len(t) for _, t in pages)
    if total > MAX_CHARS:
        # اقتطاع صريح بدل معالجة لا نهائية؛ يُوثق في README.
        trimmed, remaining = [], MAX_CHARS
        for number, text in pages:
            trimmed.append((number, text[:remaining]))
            remaining -= len(text)
            if remaining <= 0:
                break
        pages = trimmed
    if not any(t.strip() for _, t in pages):
        raise ExtractionError("لم يُستخرج أي نص من الملف (قد يكون صوراً ممسوحة)")
    return pages
