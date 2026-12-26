#!/usr/bin/env python3
"""Fetch bounded, validated lyrics from the fixed HTTPS lrclib.net API."""

import argparse
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

ALLOWED_HOST = "lrclib.net"
TIMEOUT_SECONDS = 6
MAX_RESPONSE_BYTES = 262144  # 256 KiB
MAX_LINES = 400
MAX_LINE_LENGTH = 240
USER_AGENT = "dxn.yt-music/1.0 (+https://lrclib.net)"

NOISE_BRACKET_RE = re.compile(
    r"[\(\[\{]\s*(?:official(?:\s+(?:music\s+)?(?:video|audio|lyric(?:s)?(?:\s+video)?|visualizer))?|"
    r"lyric(?:s)?(?:\s+video)?|audio|hd|hq|4k|mv|videoclip|music\s+video|visualizer|"
    r"explicit|clean|remaster(?:ed)?(?:\s+\d{4})?|topic|full\s+song|prod\.?[^)\]}]*)\s*[\)\]\}]",
    re.IGNORECASE,
)
PIPE_SUFFIX_RE = re.compile(r"\s*\|.*$")
TOPIC_SUFFIX_RE = re.compile(r"\s*-\s*topic$", re.IGNORECASE)
FEAT_RE = re.compile(r"\s*(?:[\(\[]?\s*(?:feat\.?|ft\.?|featuring)\s+[^)\]]+[\)\]]?)", re.IGNORECASE)
TOKEN_RE = re.compile(r"[a-z0-9]+")


class SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        parsed = urllib.parse.urlparse(newurl)
        if parsed.scheme != "https" or parsed.hostname != ALLOWED_HOST:
            raise urllib.error.URLError("Disallowed redirect target")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


OPENER = urllib.request.build_opener(SafeRedirectHandler())


def clamp_input(value, max_len=200):
    text = str(value or "")
    text = re.sub(r"[\x00-\x1f\x7f]+", " ", text).strip()
    return text[:max_len]


def sanitize_lyrics_block(text):
    if not isinstance(text, str) or not text.strip():
        return ""
    lines = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        cleaned = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", "", raw)
        cleaned = cleaned.replace("<", "\u2039").replace(">", "\u203a").strip()
        if len(cleaned) > MAX_LINE_LENGTH:
            cleaned = cleaned[: MAX_LINE_LENGTH - 1] + "\u2026"
        lines.append(cleaned)
        if len(lines) >= MAX_LINES:
            break
    return "\n".join(lines).strip()


def clean_artist(artist):
    text = clamp_input(artist)
    text = TOPIC_SUFFIX_RE.sub("", text).strip()
    # Keep primary artist if comma/ampersand-joined for fallback matching.
    return re.sub(r"\s+", " ", text).strip()


def clean_title(title):
    text = clamp_input(title)
    text = PIPE_SUFFIX_RE.sub("", text)
    text = NOISE_BRACKET_RE.sub("", text)
    text = FEAT_RE.sub("", text)
    text = re.sub(r"\s+", " ", text).strip(" -–—·|")
    return text


def split_artist_title(title):
    """Extract (artist, song) when YouTube titles use 'Artist - Song' format."""
    cleaned = clean_title(title)
    for sep in (" - ", " – ", " — "):
        if sep in cleaned:
            left, right = cleaned.split(sep, 1)
            left = left.strip()
            right = clean_title(right)
            if len(left) >= 2 and len(right) >= 2:
                return left, right
    return "", cleaned


def tokens(text):
    return set(TOKEN_RE.findall(str(text or "").lower()))


def fetch_json(path, params):
    query = urllib.parse.urlencode({k: v for k, v in params.items() if v != "" and v is not None})
    url = f"https://{ALLOWED_HOST}{path}?{query}"
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
        },
        method="GET",
    )
    try:
        with OPENER.open(req, timeout=TIMEOUT_SECONDS) as resp:
            if getattr(resp, "status", 200) != 200:
                return None
            raw = resp.read(MAX_RESPONSE_BYTES + 1)
            if len(raw) > MAX_RESPONSE_BYTES:
                return None
            return json.loads(raw.decode("utf-8", errors="replace"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, ValueError, OSError):
        return None


def extract_result(record):
    if not isinstance(record, dict):
        return None
    if record.get("instrumental") is True:
        return None
    synced = sanitize_lyrics_block(record.get("syncedLyrics") or "")
    plain = sanitize_lyrics_block(record.get("plainLyrics") or "")
    if not synced and not plain:
        return None
    return {
        "found": True,
        "instrumental": False,
        "synced": synced,
        "plain": plain,
        "matchedTrack": clamp_input(record.get("trackName") or "", 120),
        "matchedArtist": clamp_input(record.get("artistName") or "", 120),
    }


def score_candidate(record, want_title, want_artist, duration):
    if not isinstance(record, dict) or record.get("instrumental") is True:
        return -1.0
    has_synced = bool((record.get("syncedLyrics") or "").strip())
    has_plain = bool((record.get("plainLyrics") or "").strip())
    if not has_synced and not has_plain:
        return -1.0

    cand_title = str(record.get("trackName") or "")
    cand_artist = str(record.get("artistName") or "")
    title_want = tokens(want_title)
    title_cand = tokens(cand_title)
    if not title_want or not title_cand:
        return -1.0

    title_overlap = len(title_want & title_cand) / max(len(title_want), len(title_cand))
    title_recall = len(title_want & title_cand) / len(title_cand)
    if title_overlap < 0.45 and title_recall < 0.75:
        return -1.0

    score = title_overlap * 4.0 + title_recall * 2.0

    artist_want = tokens(want_artist)
    artist_cand = tokens(cand_artist)
    if artist_want and artist_cand:
        artist_overlap = len(artist_want & artist_cand) / len(artist_cand)
        if artist_overlap > 0:
            score += artist_overlap * 3.0
        else:
            score -= 1.0

    cand_dur = record.get("duration")
    if duration > 0 and isinstance(cand_dur, (int, float)) and cand_dur > 0:
        diff = abs(float(cand_dur) - float(duration))
        if diff <= 8:
            score += 2.0
        elif diff <= 20:
            score += 1.0
        elif diff > 75:
            score -= 2.5

    if has_synced:
        score += 0.6

    return score


def lookup_lyrics(title, artist="", album="", duration=0):
    raw_title = clamp_input(title)
    raw_artist = clean_artist(artist)
    raw_album = clamp_input(album)
    if not raw_title:
        return {"found": False, "instrumental": False, "synced": "", "plain": ""}

    # 1. Exact lookup with cleaned title/artist.
    cleaned_title = clean_title(raw_title) or raw_title
    split_art, split_song = split_artist_title(raw_title)

    primary_title = cleaned_title
    primary_artist = raw_artist
    # If the title itself contains "Artist - Song", try exact lookup with the parsed pair first
    # when raw_artist looks like a generic/channel uploader or does not match split_art.
    if split_art and split_song:
        primary_title = split_song
        if not raw_artist or not (tokens(raw_artist) & tokens(split_art)):
            primary_artist = split_art

    get_params = {
        "track_name": primary_title,
        "artist_name": primary_artist,
    }
    if raw_album:
        get_params["album_name"] = raw_album
    if duration > 0:
        get_params["duration"] = str(int(round(duration)))

    if primary_artist:
        exact = fetch_json("/api/get", get_params)
        parsed = extract_result(exact)
        if parsed:
            return parsed

    # 2. Fallback search with cleaned query.
    query = f"{primary_artist} {primary_title}".strip() if primary_artist else primary_title
    results = fetch_json("/api/search", {"q": query})
    if not isinstance(results, list) or not results:
        if primary_title != cleaned_title:
            results = fetch_json("/api/search", {"q": cleaned_title})

    best_score = 3.2
    best_record = None
    if isinstance(results, list):
        for item in results[:20]:
            s = score_candidate(item, primary_title, primary_artist, duration)
            if s > best_score:
                best_score = s
                best_record = item

    parsed = extract_result(best_record)
    if parsed:
        return parsed

    return {"found": False, "instrumental": False, "synced": "", "plain": ""}


def main():
    parser = argparse.ArgumentParser(description="Fetch lyrics from lrclib.net")
    parser.add_argument("--title", default="")
    parser.add_argument("--artist", default="")
    parser.add_argument("--album", default="")
    parser.add_argument("--duration", default="0")
    args = parser.parse_args()

    try:
        duration = float(args.duration)
        if not (0 <= duration <= 14400):
            duration = 0.0
    except ValueError:
        duration = 0.0

    payload = lookup_lyrics(args.title, args.artist, args.album, duration)
    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
