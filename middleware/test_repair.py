import os
import unittest
from unittest.mock import patch

import httpx

from router import FixedRouter
from schemas import RouteRequest


class RouterTests(unittest.IsolatedAsyncioTestCase):
    async def test_classroom_reconnect_is_actionable_without_exposing_provider_data(self):
        router = FixedRouter()
        await router.client.aclose()
        router.classroom_url = router.drive_url = "http://n8n:5678/webhook/mock"
        router.internal_token = "mock-only"
        reply = {"success": False, "status": "failed", "error_code": "OAUTH_RECONNECT_REQUIRED",
                 "http_status": 401, "error": "private provider context"}
        router.client = httpx.AsyncClient(transport=httpx.MockTransport(lambda _: httpx.Response(200, json=reply)))
        try:
            classroom = await router.route(RouteRequest(operation="classroom_list_courses", session_id="mock"))
            self.assertEqual(classroom.status, "failed")
            self.assertEqual(classroom.error_code, "OAUTH_RECONNECT_REQUIRED")
            self.assertEqual(classroom.http_status, 401)
            self.assertIn("Google Classroom - Read Only", classroom.message)
            self.assertNotIn("private provider context", classroom.model_dump_json())
            drive = await router.route(RouteRequest(operation="drive_list", session_id="mock"))
            self.assertEqual(drive.error_code, "DOWNSTREAM_REJECTED")
        finally:
            await router.close()

    async def test_asgi_health_and_authentication(self):
        from main import app
        with patch.dict(os.environ, {"MIDDLEWARE_API_KEY": "mock-auth-only"}):
            async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
                self.assertEqual((await client.get("/health")).status_code, 200)
                self.assertEqual((await client.post("/route", json={})).status_code, 401)
                self.assertEqual((await client.post("/route", headers={"X-Middleware-Key": "mock-auth-only"}, json={"operation":"arbitrary_admin","session_id":"mock"})).status_code, 422)

    async def test_verified_contracts(self):
        router = FixedRouter()
        await router.client.aclose()
        router.drive_url = router.assistant_url = "http://n8n:5678/webhook/mock"
        router.internal_token = "mock-only"
        cases = [
            ({"success": False, "error": "mock"}, "drive_list", {}, "failed"),
            ({"status": "completed", "result": {"success": False}}, "calendar_read", {}, "failed"),
            ({"ok": True, "result": {"message_id": 1, "text": "Operation failed"}}, "gmail_read", {}, "failed"),
            ({"ok": True, "result": {"message_id": 1, "text": "Delivered"}}, "drive_list", {}, "failed"),
            ({"success": True, "result": []}, "drive_list", {}, "completed"),
            ([{"success": True, "result": []}], "drive_list", {}, "completed"),
            ({}, "drive_list", {}, "failed"),
            ({"status": "confirmation_required"}, "drive_create_folder", {"name": "mock"}, "failed"),
            ({"status": "pending", "request_id": "mock-id"}, "drive_create_folder", {"name": "mock"}, "failed"),
            ({"status": "pending", "persisted": True, "request_id": "mock-id"}, "drive_create_folder", {"name": "mock"}, "confirmation_required"),
        ]
        for payload, operation, parameters, expected in cases:
            with self.subTest(operation=operation, expected=expected, payload=payload):
                calls = []

                def respond(request):
                    calls.append(request)
                    self.assertNotIn("duration_minutes", __import__("json").loads(request.content)["parameters"])
                    return httpx.Response(200, json=payload)

                router.client = httpx.AsyncClient(transport=httpx.MockTransport(respond))
                result = await router.route(RouteRequest(operation=operation, parameters=parameters, session_id="mock"))
                self.assertEqual(result.status, expected)
                self.assertEqual(len(calls), 1)
                await router.client.aclose()

    async def test_timeout_and_http_error(self):
        router = FixedRouter()
        await router.client.aclose()
        router.drive_url = "http://n8n:5678/webhook/mock"
        router.internal_token = "mock-only"
        calls = []

        def timeout(request):
            calls.append(request)
            raise httpx.ReadTimeout("mock", request=request)

        router.client = httpx.AsyncClient(transport=httpx.MockTransport(timeout))
        result = await router.route(RouteRequest(operation="drive_create_folder", parameters={"name": "mock"}, session_id="mock"))
        self.assertEqual(result.http_status, 504)
        self.assertEqual(result.status, "failed")
        self.assertEqual(len(calls), 1)
        await router.client.aclose()
        router.client = httpx.AsyncClient(transport=httpx.MockTransport(lambda r: httpx.Response(403)))
        result = await router.route(RouteRequest(operation="drive_list", session_id="mock"))
        self.assertEqual(result.http_status, 403)
        self.assertEqual(result.status, "failed")
        await router.close()

    async def test_route_boundary(self):
        router = FixedRouter()
        router.internal_token = "mock-only"
        for url in ["http://n8n:5678@evil.example/webhook/mock", "https://n8n:5678/webhook/mock", "http://n8n:5678/api/v1/workflows"]:
            router.drive_url = url
            result = await router.route(RouteRequest(operation="drive_list", session_id="mock"))
            self.assertEqual(result.error_code, "INVALID_ROUTE")
        await router.close()


if __name__ == "__main__":
    unittest.main()
