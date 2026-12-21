"""خدمة RAG: معالجة الملفات، صلاحيات الوصول، والاسترجاع بالاستشهادات."""
import math

from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from .. import models as m
from ..config import Settings
from .extraction import ExtractionError, extract_pages
from .provider import ProviderError, ProviderUnavailable, get_provider
from .storage import get_storage
from .textutil import chunk_pages


def accessible_offering_ids(db: Session, user: m.User) -> set[str] | None:
    """معرفات الشعب المتاحة للمستخدم؛ None تعني الكل (Admin)."""
    if user.role == "admin":
        return None
    if user.role == "student":
        return set(db.scalars(select(m.Enrollment.offering_id).where(
            m.Enrollment.student_id == user.id,
            m.Enrollment.status == "enrolled")))
    if user.role == "lecturer":
        return set(db.scalars(select(m.CourseOffering.id).where(
            m.CourseOffering.lecturer_id == user.id)))
    return set()


def can_access_document(db: Session, user: m.User, doc: m.Document) -> bool:
    if user.role == "admin" or doc.owner_id == user.id:
        return True
    if doc.visibility != "offering" or doc.offering_id is None:
        return False
    allowed = accessible_offering_ids(db, user)
    return allowed is None or doc.offering_id in allowed


def accessible_documents_query(db: Session, user: m.User):
    """استعلام ملفات لا يتجاوز صلاحيات المستخدم أبداً."""
    query = select(m.Document)
    if user.role == "admin":
        return query
    allowed = accessible_offering_ids(db, user) or set()
    conditions = [m.Document.owner_id == user.id]
    if allowed:
        conditions.append(
            (m.Document.visibility == "offering")
            & (m.Document.offering_id.in_(allowed)))
    return query.where(or_(*conditions))


def process_document(session_factory, settings: Settings, document_id: str) -> None:
    """مهمة خلفية: استخراج → تقسيم → embeddings → حالة جاهز/فشل."""
    db: Session = session_factory()
    try:
        doc = db.get(m.Document, document_id)
        if doc is None:
            return
        doc.status = "processing"
        doc.error_message = None
        db.commit()
        try:
            provider = get_provider(settings)
            data = get_storage(settings).read(doc.storage_key)
            pages = extract_pages(doc.extension, data)
            pieces = chunk_pages(pages)
            if not pieces:
                raise ExtractionError("لم يُستخرج أي نص من الملف")
            embeddings = provider.embed_texts([text for _, text in pieces])
            # استبدال كامل للمقاطع عند إعادة المعالجة.
            for old in list(doc.chunks):
                db.delete(old)
            db.flush()
            for index, ((page, text), embedding) in enumerate(zip(pieces, embeddings)):
                db.add(m.DocumentChunk(
                    document_id=doc.id, chunk_index=index, page_number=page,
                    content=text, embedding=[float(v) for v in embedding],
                    embedding_dim=len(embedding), char_count=len(text)))
            doc.status = "ready"
            doc.page_count = len(pages)
            doc.chunk_count = len(pieces)
            doc.embedding_provider = provider.name
            doc.embedding_model = provider.model
            doc.error_message = None
        except (ExtractionError, ProviderError, ProviderUnavailable,
                FileNotFoundError, ValueError) as exc:
            doc.status = "failed"
            doc.error_message = str(exc)[:500]
            doc.chunk_count = 0
        db.commit()
    finally:
        db.close()


def _cosine(a: list[float], b: list[float]) -> float:
    if not a or not b or len(a) != len(b):
        return 0.0
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a)) or 1.0
    nb = math.sqrt(sum(y * y for y in b)) or 1.0
    return dot / (na * nb)


def retrieve(
    db: Session, settings: Settings, user: m.User, question: str, *, top_k: int,
    offering_id: str | None = None, document_ids: list[str] | None = None,
) -> tuple[list[dict], object, bool]:
    """استرجاع مقاطع من ملفات جاهزة ضمن صلاحيات المستخدم فقط.

    يُرجع (مقاطع مرتبة مع بيانات الاستشهاد، المزود، هل توجد ملفات جاهزة أصلاً).
    المقاطع المضمّنة بمزود/نموذج مختلف عن الحالي تُستبعد حتى إعادة معالجتها،
    حتى لا تُقارن متجهات غير متوافقة.
    """
    provider = get_provider(settings)
    query = accessible_documents_query(db, user).where(m.Document.status == "ready")
    if offering_id:
        query = query.where(m.Document.offering_id == offering_id)
    if document_ids:
        query = query.where(m.Document.id.in_(document_ids))
    docs = list(db.scalars(query))
    if not docs:
        return [], provider, False
    doc_by_id = {d.id: d for d in docs}
    chunks = list(db.scalars(select(m.DocumentChunk).where(
        m.DocumentChunk.document_id.in_(doc_by_id))))
    compatible = [
        c for c in chunks
        if doc_by_id[c.document_id].embedding_provider == provider.name
        and doc_by_id[c.document_id].embedding_model == provider.model
    ]
    if not compatible:
        return [], provider, True
    q_embedding = provider.embed_texts([question])[0]
    scored = []
    for chunk in compatible:
        score = _cosine(q_embedding, [float(v) for v in chunk.embedding])
        if score > 0.02:
            doc = doc_by_id[chunk.document_id]
            scored.append((score, {
                "document_id": doc.id,
                "title": doc.title,
                "original_filename": doc.original_filename,
                "page_number": chunk.page_number,
                "chunk_index": chunk.chunk_index,
                "content": chunk.content,
                "excerpt": chunk.content[:280],
                "score": round(score, 4),
            }))
    scored.sort(key=lambda x: -x[0])
    return [item for _, item in scored[:top_k]], provider, True
