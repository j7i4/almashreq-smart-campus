#!/usr/bin/env bash
# تشغيل محلي سريع بـ SQLite وبيانات تجريبية
set -e
cd "$(dirname "$0")/.."
export DATABASE_URL="${DATABASE_URL:-sqlite:///./almashreq.db}"
.venv/bin/python -m app.seed
.venv/bin/uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
