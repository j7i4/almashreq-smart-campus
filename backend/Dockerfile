FROM python:3.12-slim

WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app
COPY alembic ./alembic
COPY alembic.ini .

# مجلد ملفات المحاضرات داخل الصورة حتى يرث الـ volume ملكية appuser
RUN mkdir -p /app/data/documents \
    && useradd --create-home appuser && chown -R appuser /app
USER appuser

EXPOSE 8000
# يطبق الترحيلات، يزرع بيانات تجريبية فقط إذا SEED_DEMO_DATA=true، ثم يشغّل السيرفر
CMD ["sh", "-c", "alembic upgrade head && if [ \"$SEED_DEMO_DATA\" = \"true\" ]; then python -m app.seed; fi && uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
