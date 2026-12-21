"""مسارات المساعد الذكي RAG: ملفات، تلخيص، سؤال وجواب، أسئلة مراجعة.

الصلاحيات: التدريسي يرفع لشعبه (مرئية لطلبتها) أو ملفات خاصة؛ الطالب يرفع
ملفات خاصة به فقط ويسأل في ملفات مواده المسجل بها وملفاته؛ Admin يدير الكل؛
قسم الحسابات لا وصول له. أي ملف خارج الصلاحية يُعامل كغير موجود (404).
"""
import hashlib
from pathlib import Path

from fastapi import (
    APIRouter, BackgroundTasks, Depends, File, Form, HTTPException, Request,
    Response, UploadFile, status,
)
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import models as m
from ..ai.extraction import ALLOWED_EXTENSIONS, ExtractionError, validate_content
from ..ai.provider import ProviderError, ProviderUnavailable, get_provider, provider_status
from ..ai.service import (
    accessible_documents_query, accessible_offering_ids, can_access_document,
    process_document, retrieve,
)
from ..ai.storage import get_storage
from ..audit import audit
from ..database import get_db
from ..deps import require_roles
from ..schemas import AiAskRequest, AiQuizRequest
from ..serializers import document_out

router = APIRouter(prefix="/ai", tags=["ai"])
ai_user = require_roles("student", "lecturer", "admin")


def _settings(request: Request):
    return request.app.state.settings


def _get_accessible_document(db: Session, user: m.User, document_id: str) -> m.Document:
    doc = db.get(m.Document, document_id)
    if doc is None or not can_access_document(db, user, doc):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "الملف غير موجود")
    return doc


def _ready_chunks(db: Session, doc: m.Document) -> list[dict]:
    if doc.status != "ready":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "الملف غير جاهز بعد" if doc.status != "failed"
            else f"فشلت معالجة الملف: {doc.error_message or 'سبب غير معروف'}")
    return [
        {"content": c.content, "page_number": c.page_number,
         "chunk_index": c.chunk_index}
        for c in doc.chunks
    ]


def _provider_or_503(request: Request):
    try:
        return get_provider(_settings(request))
    except ProviderUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc)) from exc


@router.get("/status")
def ai_status(request: Request, user: m.User = Depends(ai_user)):
    return provider_status(_settings(request))


@router.get("/documents")
def list_documents(offering_id: str | None = None,
                   user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    query = accessible_documents_query(db, user)
    if offering_id:
        query = query.where(m.Document.offering_id == offering_id)
    docs = db.scalars(query.order_by(m.Document.created_at.desc()))
    return [document_out(d) for d in docs]


@router.post("/documents", status_code=status.HTTP_201_CREATED)
async def upload_document(
    request: Request,
    background: BackgroundTasks,
    file: UploadFile = File(...),
    offering_id: str | None = Form(default=None),
    title: str | None = Form(default=None),
    user: m.User = Depends(ai_user),
    db: Session = Depends(get_db),
):
    settings = _settings(request)
    filename = Path(file.filename or "document").name
    extension = filename.rsplit(".", 1)[-1].lower() if "." in filename else ""
    if extension not in ALLOWED_EXTENSIONS:
        raise HTTPException(
            status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            "نوع الملف غير مدعوم؛ المدعوم: PDF وDOCX وPPTX وTXT")
    data = await file.read()
    max_bytes = settings.max_document_mb * 1024 * 1024
    if len(data) > max_bytes:
        raise HTTPException(
            413,
            f"حجم الملف يتجاوز الحد المسموح ({settings.max_document_mb}MB)")
    try:
        validate_content(extension, data)
    except ExtractionError as exc:
        raise HTTPException(422, str(exc)) from exc

    visibility = "private"
    if offering_id:
        offering = db.get(m.CourseOffering, offering_id)
        allowed = accessible_offering_ids(db, user)
        if offering is None or (allowed is not None and offering_id not in allowed):
            raise HTTPException(status.HTTP_404_NOT_FOUND, "المادة غير موجودة")
        # ملفات الطالب تبقى خاصة به حتى لو وُسمت بمادة؛ ملفات التدريسي/الإدارة
        # لشعبة مرئية لطلبة تلك الشعبة.
        if user.role in ("lecturer", "admin"):
            visibility = "offering"

    storage_key = get_storage(settings).save(user.id, extension, data)
    doc = m.Document(
        owner_id=user.id,
        offering_id=offering_id or None,
        title=(title or Path(filename).stem)[:250],
        original_filename=filename[:255],
        content_type=file.content_type,
        extension=extension,
        size_bytes=len(data),
        storage_key=storage_key,
        sha256=hashlib.sha256(data).hexdigest(),
        visibility=visibility,
        status="pending",
    )
    db.add(doc)
    db.flush()
    audit(db, user, "ai.document.upload", "document", doc.id,
          {"filename": filename, "offering_id": offering_id, "visibility": visibility})
    db.commit()
    background.add_task(
        process_document, request.app.state.session_factory, settings, doc.id)
    db.refresh(doc)
    return document_out(doc)


@router.get("/documents/{document_id}")
def get_document(document_id: str, user: m.User = Depends(ai_user),
                 db: Session = Depends(get_db)):
    return document_out(_get_accessible_document(db, user, document_id))


@router.post("/documents/{document_id}/reprocess")
def reprocess_document(document_id: str, request: Request, background: BackgroundTasks,
                       user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    doc = _get_accessible_document(db, user, document_id)
    if user.role != "admin" and doc.owner_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "إعادة المعالجة لمالك الملف فقط")
    if doc.status == "processing":
        raise HTTPException(status.HTTP_409_CONFLICT, "الملف قيد المعالجة حالياً")
    doc.status = "pending"
    doc.error_message = None
    db.commit()
    background.add_task(process_document, request.app.state.session_factory,
                        _settings(request), doc.id)
    return document_out(doc)


@router.delete("/documents/{document_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_document(document_id: str, request: Request,
                    user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    doc = _get_accessible_document(db, user, document_id)
    if user.role != "admin" and doc.owner_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "حذف الملف لمالكه فقط")
    storage_key = doc.storage_key
    audit(db, user, "ai.document.delete", "document", doc.id,
          {"filename": doc.original_filename})
    db.delete(doc)  # المقاطع تُحذف cascade
    db.commit()
    get_storage(_settings(request)).delete(storage_key)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/documents/{document_id}/summarize")
def summarize_document(document_id: str, request: Request,
                       user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    doc = _get_accessible_document(db, user, document_id)
    chunks = _ready_chunks(db, doc)
    provider = _provider_or_503(request)
    try:
        summary = provider.summarize(chunks)
    except ProviderError as exc:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(exc)) from exc
    return {"document_id": doc.id, "title": doc.title, "summary": summary,
            "provider": provider.name, "mode": provider_status(_settings(request))["mode"]}


@router.post("/documents/{document_id}/quiz")
def quiz_document(document_id: str, payload: AiQuizRequest, request: Request,
                  user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    doc = _get_accessible_document(db, user, document_id)
    chunks = _ready_chunks(db, doc)
    provider = _provider_or_503(request)
    try:
        questions = provider.quiz(chunks, payload.count)
    except ProviderError as exc:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(exc)) from exc
    if not questions:
        raise HTTPException(
            422,
            "تعذّر توليد أسئلة من هذا الملف؛ جرّب ملفاً أطول")
    for q in questions:
        q["document_id"] = doc.id
        q["title"] = doc.title
    return {"document_id": doc.id, "title": doc.title, "questions": questions,
            "provider": provider.name, "mode": provider_status(_settings(request))["mode"]}


@router.post("/ask")
def ask(payload: AiAskRequest, request: Request,
        user: m.User = Depends(ai_user), db: Session = Depends(get_db)):
    settings = _settings(request)
    if payload.offering_id:
        allowed = accessible_offering_ids(db, user)
        if allowed is not None and payload.offering_id not in allowed:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "المادة غير موجودة")
    if payload.document_ids:
        for document_id in payload.document_ids:
            _get_accessible_document(db, user, document_id)
    try:
        contexts, provider, has_ready = retrieve(
            db, settings, user, payload.question, top_k=payload.top_k,
            offering_id=payload.offering_id, document_ids=payload.document_ids)
    except ProviderUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc)) from exc
    except ProviderError as exc:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(exc)) from exc

    if not contexts:
        answer = (
            "لا توجد ملفات جاهزة ضمن صلاحياتك بعد. ارفع ملف محاضرة أو انتظر "
            "ملفات تدريسي المادة، ثم اسأل من جديد."
            if not has_ready else
            "لا توجد في الملفات المتاحة لك معلومات كافية للإجابة عن هذا السؤال. "
            "إن غيّرت مزود الذكاء الاصطناعي مؤخراً فقد تحتاج الملفات إعادة معالجة."
        )
        citations: list[dict] = []
    else:
        try:
            answer = provider.answer(payload.question, contexts)
        except ProviderError as exc:
            raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(exc)) from exc
        citations = [
            {"index": i, "document_id": c["document_id"], "title": c["title"],
             "original_filename": c["original_filename"],
             "page_number": c["page_number"], "chunk_index": c["chunk_index"],
             "excerpt": c["excerpt"], "score": c["score"]}
            for i, c in enumerate(contexts, start=1)
        ]
    db.add(m.AiChatMessage(user_id=user.id, role="user",
                           content=payload.question, provider=provider.name))
    db.add(m.AiChatMessage(user_id=user.id, role="assistant", content=answer,
                           citations=citations, provider=provider.name))
    db.commit()
    return {"answer": answer, "citations": citations, "provider": provider.name,
            "mode": provider_status(settings)["mode"]}


@router.get("/chat-history")
def chat_history(limit: int = 50, user: m.User = Depends(ai_user),
                 db: Session = Depends(get_db)):
    limit = max(1, min(limit, 200))
    messages = db.scalars(
        select(m.AiChatMessage)
        .where(m.AiChatMessage.user_id == user.id)
        .order_by(m.AiChatMessage.created_at.desc())
        .limit(limit))
    return [
        {"id": msg.id, "role": msg.role, "content": msg.content,
         "citations": msg.citations or [], "provider": msg.provider,
         "created_at": msg.created_at.isoformat() if msg.created_at else None}
        for msg in reversed(list(messages))
    ]
