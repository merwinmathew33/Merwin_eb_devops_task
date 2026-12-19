ARG PYTHON_IMAGE=python:3.12.8-slim-bookworm

# Stage 1: prepare and verify the application artifacts
FROM ${PYTHON_IMAGE} AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /build

COPY app.py .

# Validate syntax and precompile bytecode into /build/__pycache__
RUN python -m py_compile app.py

# Stage 2: minimal non-root runtime image
FROM ${PYTHON_IMAGE} AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080

RUN groupadd --system --gid 10001 appgroup \
    && useradd --system --uid 10001 --gid appgroup --no-create-home --shell /usr/sbin/nologin appuser

WORKDIR /app

COPY --from=builder --chown=10001:10001 /build/app.py /app/app.py
COPY --from=builder --chown=10001:10001 /build/__pycache__ /app/__pycache__

USER 10001:10001

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD python -c "import os, urllib.request; port = os.environ.get('PORT', '8080'); urllib.request.urlopen(f'http://127.0.0.1:{port}/healthz', timeout=2).read()"

CMD ["python", "/app/app.py"]
