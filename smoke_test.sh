#!/bin/sh
# smoke_test.sh — дымовые проверки HTTP-эндпоинтов Tandoor Recipes
set -u

BASE_URL="${1:-http://127.0.0.1:8080}"
FAILURES=0

check_endpoint() {
    METHOD="$1"
    PATH_URL="$2"
    EXPECTED_CODES="$3"
    URL="${BASE_URL}${PATH_URL}"

    CODE=$(curl -L -s -o /dev/null -w "%{http_code}" -X "${METHOD}" "${URL}" 2>/dev/null || echo "000")

    MATCH=0
    for EXPECTED in ${EXPECTED_CODES}; do
        if [ "${CODE}" = "${EXPECTED}" ]; then
            MATCH=1
            break
        fi
    done

    if [ "${MATCH}" -eq 1 ]; then
        printf '[OK] %s %s (got %s)\n' "${METHOD}" "${PATH_URL}" "${CODE}"
    else
        printf '[FAIL] %s %s (got %s, expected %s)\n' "${METHOD}" "${PATH_URL}" "${CODE}" "${EXPECTED_CODES}"
        FAILURES=$((FAILURES + 1))
    fi
}

check_endpoint "GET" "/broken-endpoint/" "200 302"
check_endpoint "GET" "/accounts/login/" "200 302"
check_endpoint "GET" "/api/recipe/" "200 401 403"

if [ "${FAILURES}" -gt 0 ]; then
    exit 1
fi

exit 0
