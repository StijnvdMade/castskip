#!/usr/bin/env python3
"""Historical laptop PoC reconstructed from the user-supplied script.
Connect to an existing YouTube session; try manual skipAd or monitor.
This is reference material, not the new app. Historical dependency versions
were not supplied; private protocol and actual receiver results need validation.
"""
import argparse
import json
import sys
import time
import pychromecast
import requests
from pychromecast.config import APP_YOUTUBE
from pychromecast.controllers.youtube import YouTubeController, TimeoutYouTubeSession
from casttube.YouTubeSession import (
    ACTION, COUNT, BIND_URL, SID, GSESSIONID, RID, VER, CVER, LOUNGE_ID_HEADER,
    LOUNGEIDTOKEN, TYPE, AID, CI, BIND_DATA, HEADERS,
)

def parse_events(text):
    """Decode Lounge JSON frames, including length-prefixed multi-frame replies."""
    decoder = json.JSONDecoder()
    while text.strip():
        text = text.lstrip()
        if not text.startswith("["):
            prefix, separator, text = text.partition("\n")
            if not separator or not prefix.strip().isdigit():
                raise ValueError("Unexpected Lounge framing")
            continue
        frame, end = decoder.raw_decode(text)
        for item in frame:
            if not isinstance(item, list) or len(item) != 2:
                raise ValueError("Unexpected Lounge event")
            yield item
        text = text[end:]

def skip_available(event):
    """Only accept explicit skip availability, never video-length heuristics."""
    if not isinstance(event, list) or len(event) < 2:
        return False
    if event[0] != "onAdStateChange" or not isinstance(event[1], dict):
        return False
    value = event[1].get("isSkipEnabled")
    return value is True or (isinstance(value, str) and value.lower() == "true")

class ExperimentalSession(TimeoutYouTubeSession):
    # Private casttube API: pinned dependency needed; receiver support unverified.
    def __init__(self, screen_id, timeout):
        super().__init__(screen_id, timeout)
        self.connect_timeout = timeout

    def skip_ad(self):
        self._start_session()
        self.send_skip()

    def send_skip(self):
        self._do_post(
            BIND_URL,
            data=self._format_session_params({ACTION: "skipAd", COUNT: 1}),
            headers={LOUNGE_ID_HEADER: self._lounge_token},
            params={SID: self._sid, GSESSIONID: self._gsession_id,
                    RID: self._rid, VER: 8, CVER: 1},
            session_request=True,
        )

    def poll_events(self, ack):
        params = {LOUNGEIDTOKEN: self._lounge_token, VER: 8, "v": 2,
                  RID: "rpc", SID: self._sid, GSESSIONID: self._gsession_id,
                  TYPE: "xmlhttp", "t": 1, AID: ack, CI: 1}
        params.update(BIND_DATA)
        response = requests.post(
            BIND_URL, headers={**HEADERS, LOUNGE_ID_HEADER: self._lounge_token},
            params=params, timeout=(self.connect_timeout, 45))
        response.raise_for_status()
        return list(parse_events(response.text))

def network_summary(exc):
    """Report exception types without URLs containing Lounge credentials."""
    names = []
    seen = set()
    def visit(error):
        if not isinstance(error, BaseException) or id(error) in seen:
            return
        seen.add(id(error))
        names.append(type(error).__name__)
        visit(error.__cause__)
        visit(error.__context__)
        visit(getattr(error, 'reason', None))
        for arg in error.args:
            visit(arg)
    visit(exc)
    result = ' -> '.join(dict.fromkeys(names))
    if isinstance(exc, requests.HTTPError) and exc.response is not None:
        result += f' (HTTP {exc.response.status_code})'
    return result

def monitor(session, cast, interval, diagnose=False):
    connected = False
    failures = 0
    ack = -1
    last_skip = float("-inf")
    print("Monitoring YouTube; Ctrl+C to stop. Waiting for explicit skip availability.")
    while True:
        if cast.status.app_id != APP_YOUTUBE:
            raise RuntimeError("YouTube stopped; monitoring ended")
        stage = 'YouTube session setup'
        try:
            if not connected:
                session._start_session()
                connected = True
                ack = -1
            stage = 'YouTube status request (www.youtube.com)'
            events = session.poll_events(ack)
        except requests.exceptions.SSLError:
            raise
        except (requests.ConnectionError, requests.Timeout, requests.HTTPError) as exc:
            if isinstance(exc, requests.HTTPError):
                code = exc.response.status_code if exc.response is not None else None
                if code not in (400, 404, 408, 429, 500, 502, 503, 504):
                    raise
                if code in (400, 404):
                    connected = False
            failures += 1
            print(f'{stage} failed: {network_summary(exc)}.', file=sys.stderr, flush=True)
            if failures >= 5:
                print('Stopped after 5 consecutive failures. Manual --skip-ad may still work.',
                      file=sys.stderr)
                raise
            delay = min(2 ** failures, 30)
            print(f'Retrying status connection in {delay}s ({failures}/5); no skip sent.',
                  flush=True)
            time.sleep(delay)
            continue
        failures = 0
        available = False
        for index, event in events:
            if not isinstance(index, int):
                raise ValueError("Invalid Lounge event index")
            if index <= ack:
                continue
            ack = index
            if isinstance(event, list) and event and event[0] == "onAdStateChange":
                available = skip_available(event)
            if diagnose and isinstance(event, list) and event:
                if event[0] == "onAdStateChange" and len(event) > 1 and isinstance(event[1], dict):
                    safe = {key: event[1][key] for key in
                            ("adState", "isSkipEnabled", "isSkippable", "skipTime")
                            if key in event[1] and isinstance(event[1][key], (str, int, float, bool, type(None)))}
                    print("Ad status:", json.dumps(safe))
                    print("Ad field names:", ", ".join(event[1].keys()))
        if available and not diagnose and time.monotonic() - last_skip >= 5:
            session.send_skip()
            last_skip = time.monotonic()
            print("Skip available: skipAd sent (check receiver result).")
        time.sleep(interval)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ip", required=True, help="Chromecast LAN IP")
    parser.add_argument("--timeout", type=float, default=10)
    parser.add_argument("--skip-ad", action="store_true",
                        help="Try experimental skipAd once, when Skip is visible")
    parser.add_argument("--auto", action="store_true", help="Skip on explicit YouTube skip availability")
    parser.add_argument("--diagnose", action="store_true", help="Monitor ad-status fields without sending skips")
    parser.add_argument("--interval", type=float, default=1.0)
    args = parser.parse_args()
    if args.timeout <= 0 or args.interval <= 0:
        parser.error("--timeout and --interval must be positive")
    if sum((args.skip_ad, args.auto, args.diagnose)) > 1:
        parser.error("Choose only one of --skip-ad, --auto and --diagnose")
    cast = None
    try:
        cast = pychromecast.get_chromecast_from_host(
            (args.ip, 8009, None, "Chromecast", "Chromecast"))
        controller = YouTubeController(timeout=args.timeout)
        cast.register_handler(controller)
        cast.wait(timeout=args.timeout)
        print("Cast connection established.")
        print(json.dumps({"app_id": cast.status.app_id,
                          "app": cast.status.display_name}, ensure_ascii=False))
        if cast.status.app_id != APP_YOUTUBE:
            raise RuntimeError("Start casting YouTube first; no app will be launched.")
        controller.update_screen_id()
        if not controller._screen_id:
            raise RuntimeError("YouTube did not return a screen ID.")
        print("YouTube session found.")
        if args.skip_ad:
            ExperimentalSession(controller._screen_id, args.timeout).skip_ad()
            print("Experimental skipAd request sent. Check the TV for the result; "
                  "HTTP success does not prove the ad was skipped.")
        if args.auto or args.diagnose:
            monitor(ExperimentalSession(controller._screen_id, args.timeout),
                    cast, args.interval, diagnose=args.diagnose)
        return 0
    except KeyboardInterrupt:
        print("\nMonitoring stopped.")
        return 0
    except Exception as exc:
        print(f"Operation failed ({network_summary(exc)}). Check LAN connectivity, "
              "active YouTube playback and receiver/protocol compatibility.", file=sys.stderr)
        return 1
    finally:
        if cast is not None:
            cast.disconnect()

if __name__ == "__main__":
    sys.exit(main())
