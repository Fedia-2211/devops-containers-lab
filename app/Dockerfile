FROM python:3.9-alpine3.13 AS builder
WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

FROM python:3.9-alpine3.13 

COPY --from=builder /install /usr/local 

RUN addgroup -S -g 1001 app \
   && adduser -S  -u 1001 -G app -D -H -s /sbin/nologin app

WORKDIR /app
COPY orders_api/ ./orders_api

USER 1001:1001
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2)"]

CMD ["gunicorn", "--bind", "0.0.0.0:8000", "orders_api.main:app"]
