"""How much of the bot wall is explained by the visitor identity alone?

12 videos, each requested twice: once with no visitorData (what an app that
fails to mint one sends) and once with a visitor minted from /visitor_id.
Client identity (VISIONOS 1.02, Safari UA) held constant.
"""
import json
import urllib.request

KEY = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
BASE = "https://www.youtube.com/youtubei/v1"
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Safari/605.1.15")
WEB_VER = "2.20261125.01.00"

VIDEOS = [
    ("jNQXAC9IVRw", "Me at the zoo"),
    ("dQw4w9WgXcQ", "Never Gonna Give You Up"),
    ("9bZkp7q19f0", "Gangnam Style"),
    ("kJQP7kiw5Fk", "Despacito"),
    ("aqz-KE-bpKQ", "Big Buck Bunny"),
    ("_cMxraX_5RE", "Sintel"),
    ("ScMzIvxBSi4", "Tears of Steel"),
    ("hTWKbfoikeg", "Smells Like Teen Spirit"),
    ("fJ9rUzIMcZQ", "Bohemian Rhapsody"),
    ("OPf0YbXqDm0", "Uptown Funk"),
    ("RgKAFK5djSk", "See You Again"),
    ("CevxZvSJLk8", "Roar"),
]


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
    return (post("/visitor_id", body, h).get("responseContext") or {}).get("visitorData")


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
    return ps.get("status", "?"), n


def main():
    vd = new_visitor()
    rows, ok_no, ok_yes = [], 0, 0
    for vid, name in VIDEOS:
        a, na = player(vid)
        b, nb = player(vid, vd)
        ok_no += a == "OK"
        ok_yes += b == "OK"
        rows.append((name[:22], a, na, b, nb))
    print(f"{'video':24} {'no visitor':16} {'with visitor':16}")
    for name, a, na, b, nb in rows:
        print(f"{name:24} {a+'/'+str(na):16} {b+'/'+str(nb):16}")
    print(f"\nno visitor : {ok_no}/{len(VIDEOS)} playable")
    print(f"visitor    : {ok_yes}/{len(VIDEOS)} playable")


if __name__ == "__main__":
    main()
