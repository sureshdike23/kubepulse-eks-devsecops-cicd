# ---- Stage 1: build dependencies into a virtualenv ----
FROM python:3.11-slim AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build
COPY requirements.txt .
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install -r requirements.txt \
    # Trim: drop installer tooling, bytecode caches and tests from the venv
    && /opt/venv/bin/pip uninstall -y pip setuptools 2>/dev/null || true \
    && find /opt/venv -type d -name "__pycache__" -prune -exec rm -rf {} + \
    && find /opt/venv -type d \( -name "tests" -o -name "test" \) -prune -exec rm -rf {} + \
    && find /opt/venv -name "*.pyc" -delete

# ---- Stage 2: minimal runtime image ----
FROM python:3.11-slim

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

# Non-root user (uid/gid 1000)
RUN groupadd --gid 1000 kubepulse \
    && useradd --uid 1000 --gid 1000 --no-create-home --shell /usr/sbin/nologin kubepulse

COPY --from=builder /opt/venv /opt/venv

WORKDIR /app
COPY --chown=1000:1000 main.py .
COPY --chown=1000:1000 static ./static

USER 1000:1000
EXPOSE 8000

# Access logs are emitted as JSON by the app itself, so uvicorn's are disabled.
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
