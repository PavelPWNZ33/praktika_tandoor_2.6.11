# Практическая работа по DevOps. Менеджер рецептов Tandoor Recipes

Данный проект представляет собой решение для автоматизированного развертывания, тестирования и CI/CD платформы управления рецептами **[Tandoor Recipes](https://github.com/TandoorRecipes/recipes)** (версия `2.6.11`). В рамках практической работы реализованы контейнеризация приложения с помощью Docker, автоматизация развертывания «с нуля» через POSIX-совместимый shell-скрипт (`setup.sh`) и конвейер непрерывной интеграции в **GitHub Actions** с дымовым тестированием (`smoke_test.sh`).

## 1. Структура проекта

```text
.
├── .github/
│   └── workflows/
│       └── ci.yml               # Конфигурация CI/CD пайплайна (GitHub Actions)
├── .env.example                 # Шаблон переменных окружения (без реальных секретов)
├── .gitignore                   # Исключения для Git (.env, .admin_password, reset.sh и др.)
├── ai-log.md                    # Журнал работы с ИИ-помощником
├── Dockerfile                   # Многостадийный Dockerfile для Tandoor Recipes
├── docker-compose.yml           # Compose-файл для запуска приложения и PostgreSQL
├── setup.sh                     # Скрипт автоматического развертывания «с нуля» (POSIX sh)
├── smoke_test.sh                # Скрипт дымовых проверок HTTP-эндпоинтов (POSIX sh)
└── README.md                    # Документация по проекту
```

## 2. Особенности реализации

### 2.1 Контейнеризация (Docker и Docker Compose)
Для приложения подготовлена конфигурация на базе официального стека Tandoor Recipes (`2.6.11`):

- **Многостадийный `Dockerfile`:**
  - *Stage 1 (Builder):* образ `python:3.13-alpine3.23`, установка build-зависимостей, удаление dev-зависимостей из `requirements.txt`, создание виртуального окружения (`venv`) и установка пакетов.
  - *Stage 2 (Runtime):* минимальный образ `python:3.13-alpine3.23`, перенос собранного `venv`, настройка встроенного Nginx, создание непривилегированного пользователя `appuser` (UID `1000`), настройка `HEALTHCHECK`.
- **`docker-compose.yml`:**
  - Сервис **`db_recipes`** (`postgres:16-alpine`) — база данных PostgreSQL с `healthcheck` (`pg_isready`), постоянным томом `postgresql_data` и лимитами ресурсов (`mem_limit: 512m`, `cpus: 1.0`).
  - Сервис **`web_recipes`** (`vabene1111/recipes:2.6.11`) — веб-приложение Django со встроенным Nginx (порт `80` внутри контейнера проброшен на `8080` на хосте), томами `staticfiles` и `mediafiles`, зависимостью от `db_recipes` (`condition: service_healthy`), `healthcheck` и лимитами ресурсов (`mem_limit: 1g`, `cpus: 2.0`).
  - Все параметры конфигурации передаются через `.env` (в репозитории хранится только `.env.example` с плейсхолдерами).

### 2.2 Автоматизация развертывания (`setup.sh`)
Скрипт полностью совместим с базовой оболочкой **`/bin/sh`** (проверено `sh -n setup.sh`) и идемпотентен: при повторном запуске существующий `.env` не перезаписывается, чтобы не нарушать связь с томом PostgreSQL.

### 2.3 CI/CD (GitHub Actions)
Настроен автоматический пайплайн `.github/workflows/ci.yml`, который запускается при каждом `push` и `pull_request` в ветку `main`:

1. Проверка синтаксиса `setup.sh` и `smoke_test.sh` через `sh -n`.
2. Проверка гигиены секретов (отсутствие `.env` и `.admin_password` в Git, проверка `.env.example` на отсутствие реальных ключей/паролей).
3. Валидация `docker compose config`.
4. Чистое развертывание приложения через `sh setup.sh`.
5. Запуск дымовых тестов `sh smoke_test.sh http://127.0.0.1:8080` (проверка HTTP-эндпоинтов `/setup/`, `/accounts/login/`, `/api/recipe/` с выводом `[OK]`/`[FAIL]` и кодом выхода `1` при сбое).
6. Сбор логов при ошибке и очистка стека после прогона.

## 3. Развертывание проекта

### 3.1 Требования
- Docker и Docker Compose (V2).
- Git.
- Стандартные POSIX-утилиты (`sh`, `curl`, `openssl`).

### 3.2 Шаги по запуску
1. Клонировать репозиторий:
   ```bash
   git clone https://github.com/PavelPWNZ33/praktika_tandoor_2.6.11.git
   cd praktika_tandoor_2.6.11
   ```

2. Запустить скрипт автоматического развертывания:
   ```bash
   sh setup.sh
   ```

Скрипт выполняет:
1. Проверяет наличие Docker, Docker Compose V2 и доступ к Docker-сокету.
2. Генерирует `.env` со случайными `SECRET_KEY` и `POSTGRES_PASSWORD` (если файл уже существует — использует его).
3. Запускает контейнеры командой `docker compose up -d`.
4. Ожидает готовности PostgreSQL (`healthy`) и ответа приложения по `http://localhost:8080/setup/`.
5. Создает суперпользователя `admin` (при первом запуске пароль сохраняется в `.admin_password` и выводится в терминал).
6. Выводит итоговый статус и выполняет быструю проверку доступности через `curl`.

### 3.3 Проверка работоспособности
- Статус контейнеров:
  ```bash
  docker compose ps
  ```
- Дымовые тесты:
  ```bash
  sh smoke_test.sh http://127.0.0.1:8080
  ```
- Веб-интерфейс доступен по адресу: `http://localhost:8080`
- Страница первоначальной настройки: `http://localhost:8080/setup/`
- Админ-панель Django: `http://localhost:8080/admin/`

## 4. Управление и обслуживание

### 4.1 Просмотр логов
```bash
docker compose logs -f web_recipes
docker compose logs -f db_recipes
```

### 4.2 Остановка и удаление сервисов
Остановка контейнеров с сохранением данных:
```bash
docker compose down
```

Полная очистка контейнеров и томов с данными:
```bash
docker compose down -v --remove-orphans
```
