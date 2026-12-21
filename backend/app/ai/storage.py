"""تخزين ملفات المحاضرات بواجهة قابلة للتبديل.

التنفيذ الحالي محلي منظم على القرص (مجلد DOCUMENT_STORAGE_DIR). لاحقاً يمكن
استبداله بتنفيذ S3 بنفس الواجهة (save/read/delete بمفتاح storage_key) دون
تغيير بقية الكود أو قاعدة البيانات.
"""
import os
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Protocol


class FileStorage(Protocol):
    def save(self, owner_id: str, extension: str, data: bytes) -> str: ...
    def read(self, storage_key: str) -> bytes: ...
    def delete(self, storage_key: str) -> None: ...


class LocalFileStorage:
    def __init__(self, base_dir: str):
        self.base = Path(base_dir).resolve()

    def _path(self, storage_key: str) -> Path:
        path = (self.base / storage_key).resolve()
        if self.base not in path.parents and path != self.base:
            raise ValueError("storage_key خارج مجلد التخزين")
        return path

    def save(self, owner_id: str, extension: str, data: bytes) -> str:
        now = datetime.now(timezone.utc)
        key = f"{owner_id}/{now:%Y/%m}/{uuid.uuid4().hex}.{extension}"
        path = self._path(key)
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_bytes(data)
        os.replace(tmp, path)
        return key

    def read(self, storage_key: str) -> bytes:
        return self._path(storage_key).read_bytes()

    def delete(self, storage_key: str) -> None:
        try:
            self._path(storage_key).unlink()
        except FileNotFoundError:
            pass


def get_storage(settings) -> LocalFileStorage:
    return LocalFileStorage(settings.document_storage_dir)
