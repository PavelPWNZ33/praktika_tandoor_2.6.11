#!/bin/sh
# ============================================================
# setup.sh — развёртывание Tandoor Recipes «с нуля»
# ============================================================
set -e

# Цветной вывод
if [ -t 1 ]; then
    RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; NC=''
fi

log_info()  { printf "${GREEN}[INFO]${NC} %s\n" "$1"; }
log_warn()  { printf "${YELLOW}[WARN]${NC} %s\n" "$1"; }
log_error() { printf "${RED}[ERROR]${NC} %s\n" "$1" >&2; }

# ---------- 1. Проверка зависимостей ----------
log_info "Проверка зависимостей..."
if ! command -v docker >/dev/null 2>&1; then
    log_error "Docker не найден."; exit 1
fi
if ! docker compose version >/dev/null 2>&1; then
    log_error "Docker Compose (V2) не найден."; exit 1
fi
if ! docker ps >/dev/null 2>&1; then
    log_error "Нет доступа к Docker. Добавьте пользователя в группу: sudo usermod -aG docker \$USER"; exit 1
fi
log_info "Все зависимости на месте."

# ---------- 2. Генерация .env ----------
if [ -f .env ]; then
    log_warn ".env уже существует — используем его."
else
    log_info "Генерация .env..."
    SECRET_KEY=$(openssl rand -base64 45 | tr -d '\n')
    POSTGRES_PASSWORD=$(openssl rand -hex 16)
    ADMIN_PASSWORD=$(openssl rand -hex 12)

    sed \
        -e "s|^SECRET_KEY=.*|SECRET_KEY=${SECRET_KEY}|" \
        -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${POSTGRES_PASSWORD}|" \
        -e "s|^TANDOOR_PORT=.*|TANDOOR_PORT=80|" \
        .env.example > .env
    echo "${ADMIN_PASSWORD}" > .admin_password
fi

# ---------- 3. Запуск ----------
log_info "Запуск контейнеров..."
docker compose up -d --pull always

# ---------- 4. Ожидание БД ----------
log_info "Ожидание готовности PostgreSQL..."
WAITED=0
while [ "${WAITED}" -lt 60 ]; do
    STATUS=$(docker compose ps db_recipes --format json 2>/dev/null | grep -o '"Health":"[^"]*"' | head -1 | cut -d'"' -f4)
    if [ "${STATUS}" = "healthy" ]; then
        log_info "PostgreSQL готов."
        break
    fi
    printf "."
    sleep 2
    WAITED=$((WAITED + 2))
done

# ---------- 5. Ожидание приложения ----------
# Стучимся напрямую на /setup/ (это точка входа при пустой БД)
log_info "Ожидание приложения (http://localhost:8080/setup/)..."
WAITED=0
CHECK_URL="http://localhost:8080/setup/"

while [ "${WAITED}" -lt 120 ]; do
    HTTP_CODE=$(curl -L -s -o /dev/null -w "%{http_code}" "${CHECK_URL}" 2>/dev/null || echo "000")
    if [ "${HTTP_CODE}" = "200" ] || [ "${HTTP_CODE}" = "302" ]; then
        log_info "Приложение отвечает (HTTP ${HTTP_CODE})."
        break
    fi
    printf "."
    sleep 3
    WAITED=$((WAITED + 3))
done

# ---------- 6. Создание админа ----------
if [ -f .admin_password ]; then
    ADMIN_PASSWORD=$(cat .admin_password)
    log_info "Создание суперпользователя admin..."
    docker compose exec -T web_recipes /opt/recipes/venv/bin/python manage.py shell -c "
from django.contrib.auth import get_user_model
User = get_user_model()
if not User.objects.filter(username='admin').exists():
    User.objects.create_superuser('admin', 'admin@example.com', '${ADMIN_PASSWORD}')
    print('admin создан.')
else:
    print('admin уже существует.')
" 2>/dev/null || log_warn "Не удалось создать admin."
fi

# ---------- 7. Итог ----------
echo ""
log_info "=========================================="
log_info "Развёртывание завершено!"
log_info "=========================================="
log_info "Приложение доступно: http://localhost:8080"
log_info "Страница настройки:  http://localhost:8080/setup/"
log_info "Админ-панель:        http://localhost:8080/admin/"
if [ -f .admin_password ]; then
    log_info "Логин: admin, Пароль: $(cat .admin_password)"
fi
echo ""

log_info "Быстрая проверка (curl):"
HTTP_CODE=$(curl -L -s -o /dev/null -w "%{http_code}" "http://localhost:8080/setup/" 2>/dev/null || echo "000")
if [ "${HTTP_CODE}" = "200" ] || [ "${HTTP_CODE}" = "302" ]; then
    log_info "  [OK]   GET http://localhost:8080/setup/ → HTTP ${HTTP_CODE}"
else
    log_error "  [FAIL] GET http://localhost:8080/setup/ → HTTP ${HTTP_CODE}"
    exit 1
fi
