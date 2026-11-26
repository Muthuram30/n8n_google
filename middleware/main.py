from __future__ import annotations

import hmac
import os
import httpx
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Header, HTTPException, status
from fastapi.responses import JSONResponse

from router import FixedRouter
from schemas import RouteRequest, RouteResponse


router = FixedRouter()


@asynccontextmanager
async def lifespan(_: FastAPI):
    yield
    await router.close()


docs_enabled = os.getenv("ENABLE_DOCS", "false").lower() == "true"
app = FastAPI(
    title="Personal AI Middleware",
    version="0.1.0",
    docs_url="/docs" if docs_enabled else None,
    redoc_url=None,
    openapi_url="/openapi.json" if docs_enabled else None,
    lifespan=lifespan,
)


def require_key(x_middleware_key: str | None = Header(default=None)) -> None:
    expected = os.getenv("MIDDLEWARE_API_KEY", "")
    if not expected:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Middleware authentication is not configured")
    if not x_middleware_key or not hmac.compare_digest(x_middleware_key, expected):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unauthorized")


@app.get("/health")
async def health() -> dict:
    return {
        "status": "ok",
        "inference": "n8n-only",
        "drive_route_configured": bool(router.drive_url and router.internal_token),
        "classroom_route_configured": bool(router.classroom_url and router.internal_token),
    }


@app.post("/route", response_model=RouteResponse, dependencies=[Depends(require_key)])
async def route(request: RouteRequest) -> RouteResponse:
    try:
        result = await router.route(request)
        if result.status == "failed":
            return JSONResponse(status_code=502 if result.http_status != 504 else 504, content=result.model_dump(mode="json"))
        return result
    except httpx.TimeoutException:
        raise HTTPException(status_code=504,detail="n8n timed out; check pending requests before retrying a write")
    except (httpx.HTTPError, ValueError):
        raise HTTPException(status_code=502,detail="Controlled n8n route failed")

