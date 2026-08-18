#!/usr/bin/env python3
"""watch_webhook.py — live-tail requests arriving at a webhook.site URL.

Polls the API every 2s; prints one line per new request with source IP,
method, User-Agent, and the JSON body (truncated). Useful while you fire
POSTs from the picoclaw and want a terminal-side confirmation.
"""
import argparse, json, sys, time, urllib.request

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("uuid", nargs="?", default="c25d9237-3d42-4aee-9fc0-d16c68442d49")
    ap.add_argument("--interval", type=float, default=2.0)
    args = ap.parse_args()

    api = f"https://webhook.site/token/{args.uuid}/requests?sorting=newest&per_page=25"
    seen = set()
    print(f"watching  https://webhook.site/#!/{args.uuid}\n(Ctrl-C to stop)\n")
    while True:
        try:
            with urllib.request.urlopen(api, timeout=8) as r:
                data = json.load(r).get("data", [])
        except Exception as e:
            print(f"  [poll error] {e}", file=sys.stderr)
            time.sleep(args.interval); continue

        # process oldest→newest so timeline reads naturally
        for req in reversed(data):
            rid = req["uuid"]
            if rid in seen: continue
            seen.add(rid)
            body = (req.get("content") or "")[:400]
            ua   = (req.get("headers", {}).get("user-agent") or ["-"])[0]
            tag  = (req.get("headers", {}).get("x-sent-from") or ["-"])[0]
            print(f"[{req['created_at']}] {req['method']} from {req.get('ip')} "
                  f"tag={tag} ua={ua[:40]}\n    {body}\n")
        time.sleep(args.interval)

if __name__ == "__main__":
    try: main()
    except KeyboardInterrupt: pass
