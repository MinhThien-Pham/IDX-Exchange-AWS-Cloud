#!/usr/bin/env bash
# Usage: API=https://<api-id>.execute-api.us-east-1.amazonaws.com ./curl-collection.sh
API=${API:?set API to the HTTP API invoke URL}

echo "1) Existing listing -> 200 + listing JSON"
curl -s -w '  [HTTP %{http_code}]\n' "$API/properties/R100234"

echo "2) Another listing -> 200"
curl -s -w '  [HTTP %{http_code}]\n' "$API/properties/R100236"

echo "3) Unknown ID -> 404 {\"error\": \"not found\"}"
curl -s -w '  [HTTP %{http_code}]\n' "$API/properties/NOPE"

echo "4) No route for /properties (only /properties/{id} exists) -> 404"
curl -s -w '  [HTTP %{http_code}]\n' "$API/properties"
