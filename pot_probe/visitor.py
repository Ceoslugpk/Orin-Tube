"""Does a visitor identity clear the wall on a video that is otherwise walled?

Step 1: obtain visitorData (two ways: /youtubei/v1/visitor_id, and sw.js_data).
Step 2: replay the same visionOS player POST with it in client.visitorData and
        X-Goog-Visitor-Id, on videos that were LOGIN_REQUIRED without it.
"""
import json
import urllib.request

KEY = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
BASE = f"https://www.youtube.com/youtubei/v1"
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Safari/605.1.15")
WEB_VER = "2.20261125.01.00"
WALLED = ["jNQXAC9IVRw", "9bZkp7q19f0", "kJQP7kiw5Fk", "_cMxraX_5RE", "aqz-KE-bpKQ"]
WORKS = ["dQw4w9WgXcQ"]


def post(path, body, headers):
    req = urllib.request.Request(f"{BASE}{path}?key={KEY}&prettyPrint=false",
                                 data=json.dumps(body).encode(), headers=headers)
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def get_visitor_id():
    body = {"context": {"client": {"clientName": "WEB", "clientVersion": WEB_VER,
                                   "hl": "en", "gl": "US", "userAgent": SAFARI_UA}}}
    h = {"Content-Type": "application/json", "User-Agent": SAFARI_UA,
         "X-Youtube-Client-Name": "1", "X-Youtube-Client-Version": WEB_VER,
         "Origin": "https://www.youtube.com"}
    try:
        r = post("/visitor_id", body, h)
        vd = (r.get("responseContext") or {}).get("visitorData")
        if vd:
            return vd, "visitor_id endpoint"
    except Exception as e:  # noqa: BLE001
        print("  visitor_id failed:", str(e)[:60])
    # fallback: sw.js_data
    req = urllib.request.Request("https://www.youtube.com/sw.js_data",
                                 headers={"User-Agent": SAFARI_UA})
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = r.read().decode("utf8").replace(")]}'", "", 1)
    data = json.loads(raw)
    return data[0][2][0][13][0], "sw.js_data"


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
    r = post("/player", body, h)
    ps = r.get("playabilityStatus") or {}
    sd = r.get("streamingData") or {}
    n = len([f for f in (sd.get("adaptiveFormats") or []) if f.get("url")])
    n += len([f for f in (sd.get("formats") or []) if f.get("url")])
    return ps.get("status", "?"), n, (ps.get("reason") or "")[:38]


def main():
    vd, how = get_visitor_id()
    print(f"visitorData from {how}: {vd[:40]}... ({len(vd)} chars)\n")
    print(f"{'video':14} {'no visitor':22} {'with visitor':22}")
    for vid in WALLED + WORKS:
        a = player(vid)
        b = player(vid, vd)
        print(f"{vid:14} {a[0]+'/'+str(a[1]):22} {b[0]+'/'+str(b[1]):22} {b[2]}")
    # second round with the same visitor: does it stick?
    print("\nreplay with the same visitor (stability):")
    for vid in WALLED:
        s, n, why = player(vid, vd)
        print(f"  {vid}: {s}/{n} {why}")


if __name__ == "__main__":
    main()
