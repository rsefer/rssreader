#!/usr/bin/env python3
"""Snapshot current public headlines into rssreader/Resources/DemoFeed.json.

The demo mode (`-demo-data` launch argument) serves this file through a fake
FreshRSS server, so screenshots show real, current publications without
touching a personal account. Re-run this script to refresh the snapshot.
"""

import concurrent.futures
import email.utils
import html
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urljoin

OUTPUT = Path(__file__).resolve().parent.parent / "rssreader" / "Resources" / "DemoFeed.json"
USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
ITEMS_PER_FEED = 8
ITEMS_PER_FEED_URL = 3  # per feed URL, so multi-section publications stay varied
# Shopping roundups, partisan politics, crime and obituaries make poor showcase content.
EXCLUDE = re.compile(r"\b(trump|hegseth|white house|senate|congress|fcc|execution|fort hood|crimes? against humanity|accused|china|charged|plead guilty|dies at|deals?|discount(ed)?|coupons?|cyber monday|black friday|save up to|best .* of 2026)\b", re.I)
MAX_IMAGE_BYTES = 1_500_000

MEDIA = "{http://search.yahoo.com/mrss/}"
ATOM = "{http://www.w3.org/2005/Atom}"
DC = "{http://purl.org/dc/elements/1.1/}"
CONTENT = "{http://purl.org/rss/1.0/modules/content/}"

# (publication, home page, [feed URLs])
FEEDS = [
    ("The New York Times", "https://www.nytimes.com", [
        "https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml",
        "https://rss.nytimes.com/services/xml/rss/nyt/Business.xml",
        "https://rss.nytimes.com/services/xml/rss/nyt/Technology.xml",
        "https://rss.nytimes.com/services/xml/rss/nyt/Sports.xml",
        "https://rss.nytimes.com/services/xml/rss/nyt/Arts.xml",
        "https://rss.nytimes.com/services/xml/rss/nyt/Science.xml",
    ]),
    ("ESPN", "https://www.espn.com", ["https://www.espn.com/espn/rss/news"]),
    ("BBC News", "https://www.bbc.com/news", ["https://feeds.bbci.co.uk/news/rss.xml"]),
    ("NPR", "https://www.npr.org", ["https://feeds.npr.org/1001/rss.xml"]),
    ("The Washington Post", "https://www.washingtonpost.com", ["https://feeds.washingtonpost.com/rss/national"]),
    ("Bloomberg", "https://www.bloomberg.com", ["https://feeds.bloomberg.com/markets/news.rss"]),
    ("WIRED", "https://www.wired.com", ["https://www.wired.com/feed/rss"]),
    ("The Verge", "https://www.theverge.com", ["https://www.theverge.com/rss/index.xml"]),
    ("Ars Technica", "https://arstechnica.com", ["https://feeds.arstechnica.com/arstechnica/index"]),
    # No ads, paywall, or cookie banner, and the pages follow the system's light and dark appearance, so
    # screenshots show the article rather than blocked ad slots (tried and rejected: NASA, ProPublica, Quanta,
    # Our World in Data, The Conversation).
    ("Apple Newsroom", "https://www.apple.com/newsroom", ["https://www.apple.com/newsroom/rss-feed.rss"]),
]


def fetch(url, timeout=20):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def strip_tags(value):
    text = re.sub(r"<[^>]+>", " ", value or "")
    return re.sub(r"\s+", " ", html.unescape(text)).strip()


def parse_date(value):
    if not value:
        return None
    try:
        return int(email.utils.parsedate_to_datetime(value).timestamp())
    except (TypeError, ValueError):
        pass
    try:
        return int(datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp())
    except ValueError:
        return None


def first_image_in(markup):
    match = re.search(r"<img[^>]+src\s*=\s*['\"]([^'\"]+)['\"]", html.unescape(markup or ""), re.I)
    return match.group(1) if match else None


def parse_entries(data):
    root = ET.fromstring(data)
    for node in root.iter():
        if node.tag == "item":
            image = None
            for child in node.iter():
                if child.tag in (MEDIA + "content", MEDIA + "thumbnail") and child.get("url"):
                    medium = child.get("medium") or child.get("type") or "image"
                    if "image" in medium or child.tag == MEDIA + "thumbnail":
                        image = image or child.get("url")
            for enclosure in node.iter("enclosure"):
                if (enclosure.get("type") or "").startswith("image"):
                    image = image or enclosure.get("url")
            body = node.findtext(CONTENT + "encoded") or node.findtext("description") or ""
            yield {
                "title": strip_tags(node.findtext("title")),
                "url": (node.findtext("link") or "").strip(),
                "author": strip_tags(node.findtext(DC + "creator")),
                "published": parse_date(node.findtext("pubDate")),
                "summary": strip_tags(node.findtext("description")),
                "image": image or first_image_in(body),
            }
        elif node.tag == ATOM + "entry":
            link = next((l.get("href") for l in node.findall(ATOM + "link") if l.get("rel", "alternate") == "alternate"), "")
            body = node.findtext(ATOM + "content") or node.findtext(ATOM + "summary") or ""
            image = next((c.get("url") for c in node.iter() if c.tag in (MEDIA + "content", MEDIA + "thumbnail") and c.get("url")), None)
            yield {
                "title": strip_tags(node.findtext(ATOM + "title")),
                "url": link,
                "author": strip_tags(node.findtext(f"{ATOM}author/{ATOM}name")),
                "published": parse_date(node.findtext(ATOM + "published") or node.findtext(ATOM + "updated")),
                "summary": strip_tags(node.findtext(ATOM + "summary")) or strip_tags(body)[:280],
                "image": image or first_image_in(body),
            }


def og_image(page_url):
    try:
        page = fetch(page_url, timeout=15)[:400_000].decode("utf-8", "ignore")
    except Exception:
        return None
    for pattern in (
        r"<meta[^>]+(?:property|name)=['\"](?:og:image|twitter:image)['\"][^>]+content=['\"]([^'\"]+)['\"]",
        r"<meta[^>]+content=['\"]([^'\"]+)['\"][^>]+(?:property|name)=['\"](?:og:image|twitter:image)['\"]",
    ):
        match = re.search(pattern, page, re.I)
        if match:
            return urljoin(page_url, html.unescape(match.group(1)))
    return None


def upgrade_image(url):
    # BBC feeds expose 240px thumbnails; the CDN serves larger renditions on request.
    return re.sub(r"/ace/standard/240/", "/ace/standard/800/", url) if "ichef.bbci.co.uk" in url else url


def image_is_usable(url):
    try:
        request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(request, timeout=20) as response:
            if not response.headers.get("Content-Type", "").startswith("image/"):
                return False
            declared = response.headers.get("Content-Length")
            if declared is not None:
                return int(declared) <= MAX_IMAGE_BYTES
            return len(response.read(MAX_IMAGE_BYTES + 1)) <= MAX_IMAGE_BYTES
    except Exception:
        return False


def collect_url(publication, feed_url, limit, seen):
    try:
        entries = list(parse_entries(fetch(feed_url)))
    except Exception as error:
        print(f"  ! {feed_url}: {error}", file=sys.stderr)
        return []
    entries = [
        e for e in entries
        if e["title"] and e["url"].startswith("http") and e["published"]
        and not EXCLUDE.search(e["title"]) and e["url"] not in seen
    ]
    entries.sort(key=lambda e: e["published"], reverse=True)

    chosen = []
    for entry in entries:
        if len(chosen) >= limit:
            break
        image = entry["image"]
        if image and "tracking" in image:  # NPR feeds embed a 1x1 tracking pixel
            image = None
        image = image or og_image(entry["url"])
        image = upgrade_image(image) if image else None
        if image and image.startswith("http") and "default-wide" not in image and image_is_usable(image):
            chosen.append({**entry, "image": image, "feed": publication})
            seen.add(entry["url"])
    return chosen


def collect(publication, home, feed_urls):
    seen = set()
    limit = ITEMS_PER_FEED if len(feed_urls) == 1 else ITEMS_PER_FEED_URL
    chosen = [item for url in feed_urls for item in collect_url(publication, url, limit, seen)]
    print(f"{publication}: {len(chosen)} items with images")
    return chosen


def interleave(groups):
    """Round-robin across publications, keeping each one's own newest-first order."""
    ordered = []
    queues = [list(group) for group in groups if group]
    while any(queues):
        for queue in queues:
            if queue:
                ordered.append(queue.pop(0))
    return ordered


def main():
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(FEEDS)) as pool:
        results = list(pool.map(lambda f: collect(*f), FEEDS))

    feeds = [
        {"id": f"feed/{urls[0]}", "title": title, "htmlUrl": home}
        for (title, home, urls), items in zip(FEEDS, results)
        if items
    ]
    feed_ids = {feed["title"]: feed["id"] for feed in feeds}
    items = interleave(results)
    for index, item in enumerate(items):
        item["id"] = f"tag:google.com,2005:reader/item/demo{index:04d}"
        item["feedID"] = feed_ids[item.pop("feed")]

    payload = {"generated": datetime.now(timezone.utc).isoformat(timespec="seconds"), "feeds": feeds, "items": items}
    OUTPUT.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n")
    print(f"Wrote {len(items)} items from {len(feeds)} feeds to {OUTPUT}")


if __name__ == "__main__":
    main()
