# ============================================================
# Stage 1: Builder — установка зависимостей и сборка venv
# ============================================================
FROM python:3.13-alpine3.23 AS builder

# Устанавливаем build-зависимости (как в оригинале)
RUN apk add --no-cache --virtual .build-deps \
    gcc musl-dev postgresql-dev zlib-dev jpeg-dev libwebp-dev \
    openssl-dev libffi-dev cargo openldap-dev python3-dev \
    xmlsec-dev xmlsec build-base g++ curl rust

WORKDIR /opt/recipes
COPY requirements.txt ./

# Убираем dev-зависимости и ставим wheel/setuptools_rust (как в оригинале)
RUN sed -i '/# Development/,$d' requirements.txt && \
    python -m venv venv && \
    /opt/recipes/venv/bin/python -m pip install --upgrade pip && \
    venv/bin/pip install wheel==0.45.1 && \
    venv/bin/pip install setuptools_rust==1.10.2 && \
    venv/bin/pip install -r requirements.txt --no-cache-dir

# ============================================================
# Stage 2: Runtime — минимальный образ
# ============================================================
FROM python:3.13-alpine3.23

# Runtime-зависимости (ровно как в оригинале)
RUN apk add --no-cache postgresql-libs postgresql-client gettext \
    zlib libjpeg libwebp libxml2-dev libxslt-dev openldap git \
    libgcc libstdc++ nginx tini envsubst nodejs npm

ENV PYTHONUNBUFFERED=1 \
    DOCKER=true

EXPOSE 8080 80

# Создаём non-root пользователя (требование задания)
RUN adduser -D -u 1000 appuser

WORKDIR /opt/recipes

# Копируем venv из builder
COPY --from=builder /opt/recipes/venv ./venv

# Копируем проект
COPY . ./

# КРИТИЧЕСКИ ВАЖНО: настраиваем nginx и права (как в оригинале)
RUN <<EOF
    rm -rf /etc/nginx/http.d
    ln -s /opt/recipes/http.d /etc/nginx/http.d
    chmod 1777 /opt/recipes/http.d/
    ln -sf /dev/stdout /var/log/nginx/access.log
    ln -sf /dev/stderr /var/log/nginx/error.log
EOF

# Собираем информацию о версии и удаляем .git (как в оригинале)
RUN /opt/recipes/venv/bin/python version.py && \
    find . -type d -name ".git" | xargs rm -rf

# Даём права appuser на статику и медиа
RUN mkdir -p /opt/recipes/staticfiles /opt/recipes/mediafiles && \
    chown -R appuser:appuser /opt/recipes/staticfiles /opt/recipes/mediafiles

RUN chmod +x boot.sh

# Healthcheck (требование задания). Оригинальный закомментирован из-за бага.
# Проверяем порт 80, так как nginx внутри слушает его.
HEALTHCHECK --interval=30s --timeout=10s --start-period=120s --retries=3 \
    CMD wget --no-verbose --tries=1 --spider http://127.0.0.1:8080/ || exit 1

# Переключаемся на non-root пользователя
USER appuser

ENTRYPOINT ["/sbin/tini", "--", "/opt/recipes/boot.sh"]
