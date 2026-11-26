from __future__ import annotations

import os
from urllib.parse import urlsplit

import httpx

from schemas import Operation, RouteRequest, RouteResponse, WRITE_OPERATIONS


SERVICE_FAILURES = {
    ("gmail", "GMAIL_FAILED"): "The Gmail request failed. Check its n8n execution for details.",
    ("calendar", "CALENDAR_FAILED"): "The Calendar request failed. Check its n8n execution for details.",
    ("classroom", "CLASSROOM_READ_FAILED"): "The Classroom read failed. Check its n8n execution for details.",
    ("classroom", "OAUTH_RECONNECT_REQUIRED"): "Reconnect Google Classroom - Read Only in n8n with offline access, then try again.",
}


class FixedRouter:
    def __init__(self) -> None:
        self.assistant_url = os.getenv("N8N_ASSISTANT_WEBHOOK_URL", "").strip()
        self.drive_url = os.getenv("N8N_DRIVE_WEBHOOK_URL", "").strip()
        self.classroom_url = os.getenv("N8N_CLASSROOM_WEBHOOK_URL", "").strip()
        self.internal_token = os.getenv("PERSONAL_AI_INTERNAL_TOKEN", "")
        timeout = float(os.getenv("N8N_REQUEST_TIMEOUT_SECONDS", "45"))
        self.client = httpx.AsyncClient(timeout=timeout, follow_redirects=False, trust_env=False)

    async def close(self) -> None:
        await self.client.aclose()

    async def route(self, request: RouteRequest) -> RouteResponse:
        write = request.operation in WRITE_OPERATIONS
        service = request.operation.value.split("_", 1)[0]
        enabled = {x.strip().lower() for x in os.getenv("ENABLED_SERVICES", "gmail,calendar,drive,classroom").split(",")}
        if service not in enabled:
            return RouteResponse(operation=request.operation, status="blocked", requires_telegram_confirmation=False,
                                 error_code="SERVICE_DISABLED", message="This service is disabled in the local setup.")
        if service in {"gmail", "calendar"}:
            url = self.assistant_url
        elif service == "drive":
            url = self.drive_url
        else:
            url = self.classroom_url

        def failure(code: str, message: str, http_status: int) -> RouteResponse:
            return RouteResponse(operation=request.operation, status="failed",
                                 requires_telegram_confirmation=write, error_code=code,
                                 http_status=http_status, message=message)

        if not url or not self.internal_token:
            return failure("NOT_CONFIGURED", "Private route is not configured.", 503)
        target = urlsplit(url)
        if (target.scheme != "http" or target.hostname not in {"n8n", "localhost", "127.0.0.1"}
                or target.username or target.password or target.query or target.fragment
                or not target.path.startswith("/webhook/")):
            return failure("INVALID_ROUTE", "Private route configuration is invalid.", 502)
        try:
            response = await self.client.post(
                url, json=request.model_dump(mode="json", by_alias=True, exclude_none=True),
                headers={"X-Personal-AI-Token": self.internal_token})
            if not response.is_success:
                return failure("DOWNSTREAM_HTTP_ERROR", "n8n returned an HTTP error.", response.status_code)
            data = response.json()
        except httpx.TimeoutException:
            return failure("DOWNSTREAM_TIMEOUT", "n8n timed out. Check pending requests before retrying a write.", 504)
        except (httpx.HTTPError, ValueError):
            return failure("DOWNSTREAM_UNAVAILABLE", "The private service returned no usable response.", 502)

        # Normalize the n8n item envelope only. Email and attachment content is not an envelope.
        if isinstance(data, list) and len(data) == 1:
            data = data[0]
        if isinstance(data, dict) and set(data) == {"json"}:
            data = data["json"]
        if not isinstance(data, dict):
            return failure("UNVERIFIED_RESULT", "n8n returned no verified service result.", 502)
        if data.get("success") is False or data.get("status") == "failed" or data.get("error"):
            code = data.get("error_code")
            message = SERVICE_FAILURES.get((service, code)) if isinstance(code, str) else None
            if message is not None:
                provider_status = data.get("http_status")
                if not isinstance(provider_status, int) or not 400 <= provider_status <= 599:
                    provider_status = 502
                return failure(code, message, provider_status)
            return failure("DOWNSTREAM_REJECTED", "The service reported a failure. Check its n8n execution for details.", 502)
        nested = data.get("result")
        if isinstance(nested, dict) and (nested.get("success") is False or nested.get("error")):
            return failure("DOWNSTREAM_REJECTED", "The service reported a failure. Check its n8n execution for details.", 502)
        if "ok" in data and isinstance(nested, dict) and "message_id" in nested:
            return failure("DELIVERY_RECEIPT", "A Telegram delivery receipt does not verify the service operation.", 502)
        if write:
            request_id = data.get("request_id")
            if (not isinstance(request_id, str) or not request_id.strip()
                    or data.get("status") not in {"pending", "confirmation_required"}
                    or data.get("persisted") is not True):
                return failure("UNVERIFIED_CONFIRMATION", "n8n did not prove a saved pending request. Check the confirmation table before retrying.", 502)
            return RouteResponse(operation=request.operation, status="confirmation_required",
                                 request_id=request_id, requires_telegram_confirmation=True,
                                 message="The saved request is awaiting Telegram approval.")
        if data.get("success") is not True or "result" not in data or data["result"] is None:
            return failure("UNVERIFIED_RESULT", "n8n returned no verified service result.", 502)
        return RouteResponse(operation=request.operation, status="completed", result=data,
                             requires_telegram_confirmation=False,
                             message="The service returned a verified read result.")
