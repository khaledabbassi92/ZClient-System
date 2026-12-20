from __future__ import annotations

import argparse
import asyncio
import getpass
import json
import os
import sys
from typing import Any

from .client import AegisClient, AegisConfig
from .exceptions import AegisError


def _pretty(value: Any) -> str:
    return json.dumps(value, indent=2, ensure_ascii=False, default=str)


async def _print_events(client: AegisClient) -> None:
    async for event in client.events():
        print("\n[SERVER] " + _pretty(event), flush=True)


async def _run(args: argparse.Namespace) -> int:
    config = AegisConfig(
        base_url=args.url,
        timeout=args.timeout,
        verify_tls=not args.insecure,
    )
    async with AegisClient(config) as client:
        if args.action == "health":
            print(_pretty(await client.health()))
            return 0
        if args.action == "servers":
            print(_pretty(await client.servers()))
            return 0

        password = getpass.getpass("Password: ")
        auth = (
            await client.register(args.username, password)
            if args.action == "register"
            else await client.login(args.username, password)
        )
        print("Account card:")
        print(_pretty(auth.get("card", {})))
        print("Opening live session...")
        print(_pretty(await client.connect()))

        event_task = asyncio.create_task(_print_events(client))
        print("Session active. Use /command, :chat MESSAGE, :complete PREFIX, :ping, :card, :quit.")
        try:
            while True:
                try:
                    line = (await asyncio.to_thread(input, "aegis> ")).strip()
                except (EOFError, KeyboardInterrupt):
                    break
                if not line:
                    continue
                if line in {":quit", ":exit"}:
                    break
                if line.startswith("/"):
                    await client.command(line)
                elif line.startswith(":chat "):
                    await client.chat(line[6:])
                elif line.startswith(":complete "):
                    await client.autocomplete(line[10:])
                elif line == ":ping":
                    await client.ping()
                elif line == ":card":
                    print(_pretty(await client.player_card()))
                else:
                    print("Unknown local command. Use /command, :chat, :complete, :ping, :card, or :quit.")
        finally:
            event_task.cancel()
            await asyncio.gather(event_task, return_exceptions=True)
            await client.disconnect()
    return 0


def main() -> None:
    parser = argparse.ArgumentParser(prog="aegis", description="Aegis Quarantine Python client")
    parser.add_argument("--url", default=os.getenv("AEGIS_URL", "http://127.0.0.1:8090"))
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("--insecure", action="store_true", help="Disable TLS verification for local testing only")
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("health", help="Check gateway health")
    sub.add_parser("servers", help="List registered shards")
    for action in ("login", "register"):
        command = sub.add_parser(action)
        command.add_argument("username")
    args = parser.parse_args()
    try:
        raise SystemExit(asyncio.run(_run(args)))
    except AegisError as exc:
        print(f"Aegis error: {exc}", file=sys.stderr)
        raise SystemExit(2) from exc


if __name__ == "__main__":
    main()
