"""A/B probe: our visionOS request shape vs yt-dlp's, same videos, same IP.

One variable at a time: user-agent, deviceModel, osVersion.
Reports playabilityStatus + count of plain (non-SABR) stream URLs.
"""
import json
import urllib.request

KEY = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
URL = f"https://www.youtube.com/youtubei/v1/player?key={KEY}&prettyPrint=false"

OURS_UA = "com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)"
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Safari/605.1.15")

VARIANTS = {
    "ours   mobileUA 14,1 25.6": dict(ua=OURS_UA,   model="RealityDevice14,1", osv="25.6.0.23O471"),
    "ytdlp  safariUA 17,1 26.5": dict(ua=SAFARI_UA, model="RealityDevice17,1", osv="26.5.23O471"),
    "safariUA only    14,1 25.6": dict(ua=SAFARI_UA, model="RealityDevice14,1", osv="25.6.0.23O471"),
    "ids only  mobileUA 17,1 26.5": dict(ua=OURS_UA,   model="RealityDevice17,1", osv="26.5.23O471"),
}

VIDEOS = ["jNQXAC9IVRw", "dQw4w9WgXcQ", "9bZkp7q19f0", "kJQP7kiw5Fk", "_cMxraX_5RE", "aqz-KE-bpKQ"]


def player(vid, v):
    client = {
        "clientName": "VISIONOS", "clientVersion": "1.02",
        "deviceMake": "Apple", "deviceModel": v["model"],
        "osName": "visionOS", "osVersion": v["osv"],
        "hl": "en", "gl": "US", "userAgent": v["ua"], "utcOffsetMinutes": 0,
    }
    body = json.dumps({
        "context": {"client": client, "user": {"lockedSafetyMode": False},
                    "request": {"useSsl": True}},
        "videoId": vid,
        "playbackContext": {"contentPlaybackContext": {"html5Preference": "HTML5_PREF_WANTS"}},
    }).encode()
    headers = {
        "Content-Type": "application/json", "User-Agent": v["ua"],
        "X-Youtube-Client-Name": "101", "X-Youtube-Client-Version": "1.02",
        "X-Goog-Api-Format-Version": "2", "Origin": "https://www.youtube.com",
    }
    req = urllib.request.Request(URL, data=body, headers=headers)
    try:
        r = json.load(urllib.request.urlopen(req, timeout=30))
    except Exception as e:  # noqa: BLE001
        return "HTTPERR", 0, str(e)[:40]
    ps = r.get("playabilityStatus") or {}
    status = ps.get("status", "?")
    reason = (ps.get("reason") or "")[:40]
    sd = r.get("streamingData") or {}
    urls = [f for f in (sd.get("adaptiveFormats") or []) if f.get("url")]
    urls += [f for f in (sd.get("formats") or []) if f.get("url")]
    return status, len(urls), reason


def main():
    print(f"{'variant':30} " + " ".join(f"{v[:13]:>14}" for v in VIDEOS))
    for name, v in VARIANTS.items():
        row = []
        for vid in VIDEOS:
            status, nurls, reason = player(vid, v)
            row.append(f"OK/{nurls}" if status == "OK" else f"{status[:13]}")
            if status != "OK":
                print(f"    {name} {vid}: {status} {reason}")
        print(f"{name:30} " + " ".join(f"{c:>14}" for c in row))


if __name__ == "__main__":
    main()
