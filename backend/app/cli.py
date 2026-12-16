"""Console entry: `meetnote-backend` or `python -m app`."""

from __future__ import annotations

import os


def main() -> None:
    import uvicorn

    host = os.environ.get("MEETNOTE_HOST", "0.0.0.0")
    port = int(os.environ.get("MEETNOTE_PORT", "8000"))
    uvicorn.run("app.main:app", host=host, port=port, factory=False)


if __name__ == "__main__":
    main()
