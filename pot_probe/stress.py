"""Failure-mode probes.

A. Garbage visitor  -> is a bad identity worse than none?
B. Request storm    -> do walls appear after N rapid player calls (binge-watch)?
C. Visitor refresh  -> after a wall, does a new visitor recover?
"""
import json
import time
import urllib.request

KEY = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
BASE = "https://www.youtube.com/youtubei/v1"
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Safari/605.1.15")
WEB_VER = "2.20261125.01.00"


def post(path, body, headers):
    req = urllib.request.Request(f"{BASE}{path}?key={KEY}&prettyPrint=false",
                                 data=json.dumps(body).encode(), headers=headers)
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def new_visitor():
    body = {"context": {"client": {"clientName": "WEB", "clientVersion": WEB_VER,
                                   "hl": "en", "gl": "US", "userAgent": SAFARI_UA}}}
    h = {"Content-Type": "application/json", "User-Agent": SAFARI_UA,
         "X-Youtube-Client-Name": "1", "X-Youtube-Client-Version": WEB_VER,
         "Origin": "https://www.youtube.com"}
    r = post("/visitor_id", body, h)
    return (r.get("responseContext") or {}).get("visitorData")


def player(vid, visitor=None):
    client = {"clientName": "VISIONOS", "clientVersion": "1.02", "deviceMake": "Apple",
              "deviceModel": "RealityDevice17,1", "osName": "visionOS",
              "osVersion": "26.5.23O471", "hl": "en", "gl": "US",
              "userAgent": SAFARI_UA, "utcOffsetMinutes": 0}
    if visitor:
        client["visitorData"] = visitor
    body = {"context": {"client": client, "user": {"lockedSafetyMode": False},
                        "request": {"useSsl": True}},
            "videoId": vid,
            "playbackContext": {"contentPlaybackContext": {"html5Preference": "HTML5_PREF_WANTS"}}}
    h = {"Content-Type": "application/json", "User-Agent": SAFARI_UA,
         "X-Youtube-Client-Name": "101", "X-Youtube-Client-Version": "1.02",
         "X-Goog-Api-Format-Version": "2", "Origin": "https://www.youtube.com"}
    if visitor:
        h["X-Goog-Visitor-Id"] = visitor
    try:
        r = post("/player", body, h)
    except Exception as e:  # noqa: BLE001
        return "HTTPERR", str(e)[:30]
    ps = r.get("playabilityStatus") or {}
    return ps.get("status", "?"), (ps.get("reason") or "")[:34]


def main():
    vid = "aqz-KE-bpKQ"
    good = new_visitor()
    print("A. identity quality")
    print("   garbage visitor :", player(vid, "GARBAGE-NOT-A-REAL-VISITOR-000000000000"))
    print("   truncated       :", player(vid, good[:20]))
    print("   real visitor    :", player(vid, good))
    print("   no visitor      :", player(vid, None))

    print("\nB. storm: 24 rapid player calls, one visitor, 3 videos rotating")
    vids = [vid, "jNQXAC9IVRw", "9bZkp7q19f0"]
    fails = 0
    t0 = time.time()
    for i in range(24):
        st, why = player(vids[i % 3], good)
        if st != "OK":
            fails += 1
            print(f"   #{i:02d} {st} {why}")
    dt = time.time() - t0
    print(f"   {24 - fails}/24 OK in {dt:.1f}s ({dt/24*1000:.0f} ms/call)")

    print("\nC. recovery: force a wall with a garbage visitor, then refresh")
    print("   garbage :", player(vid, "GARBAGE-NOT-A-REAL-VISITOR-000000000000"))
    fresh = new_visitor()
    print("   fresh   :", player(vid, fresh), " (new string:", fresh[:16] + "...)")


if __name__ == "__main__":
    main()
