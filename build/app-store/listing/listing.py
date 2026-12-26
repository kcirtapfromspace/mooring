"""Fill in the App Store page from listing.json and pictures/.

    python3 listing.py            show what is there and what would change
    python3 listing.py --apply    write it to App Store Connect

The app must already exist on App Store Connect (Apple only lets a person
create it). Never submits for review. Reads the API key from ~/.private_keys.
Safe to run again: it updates what is there.
"""
import base64, glob, hashlib, json, os, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
L = json.load(open(HERE + "/listing.json", encoding="utf-8"))
PICTURES = sorted(glob.glob(HERE + "/pictures/*.png"))
APPLY = "--apply" in sys.argv
LOCALE = "en-US"

for field, most in dict(name=30, subtitle=30, keywords=100, promotional_text=170, description=4000, review_notes=4000).items():
    n = len(L[field].encode() if field == "keywords" else L[field])
    print(f"{field}: {n} of {most}")
    if n > most:
        sys.exit(f"{field} is too long")


def token():
    keys = os.path.expanduser("~/.private_keys")
    conf = json.load(open(keys + "/asc_api_key.json"))
    b64 = lambda raw: base64.urlsafe_b64encode(raw).rstrip(b"=")
    now = int(time.time())
    claims = {"iss": conf["issuer_id"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
    message = b64(json.dumps({"alg": "ES256", "kid": conf["key_id"], "typ": "JWT"}).encode()) + b"." + b64(json.dumps(claims).encode())
    der = subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", f"{keys}/AuthKey_{conf['key_id']}.p8"],
                         input=message, capture_output=True, check=True).stdout
    at, parts = (2 if der[1] < 128 else 3), []
    for _ in range(2):
        size = der[at + 1]
        parts.append(int.from_bytes(der[at + 2:at + 2 + size], "big").to_bytes(32, "big"))
        at += 2 + size
    return (message + b"." + b64(b"".join(parts))).decode()


TOKEN = token()


def call(method, path, body=None, absent_ok=False):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    r = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode(),
                               headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    try:
        raw = urllib.request.urlopen(r, timeout=30).read()
        return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        if absent_ok and e.code == 404: return {}
        sys.exit(f"{method} {path}: {e.code} {e.read().decode()[:6000]}")


get = lambda path: call("GET", path)
ref = lambda kind, id: {"data": {"type": kind, "id": id}}


def patch(kind, id, attributes=None, relationships=None):
    data = {"type": kind, "id": id}
    if attributes: data["attributes"] = attributes
    if relationships: data["relationships"] = relationships
    print("  update", kind, ", ".join([*(attributes or {}), *(relationships or {})]))
    if APPLY: call("PATCH", f"/v1/{kind}/{id}", {"data": data})


def post(kind, attributes=None, relationships=None, included=None, version="v1"):
    data = {"type": kind}
    if attributes: data["attributes"] = attributes
    if relationships: data["relationships"] = relationships
    print("  create", kind)
    if APPLY: return call("POST", f"/{version}/{kind}", {"data": data, **({"included": included} if included else {})})["data"]


apps = [a for a in get("/v1/apps?limit=200")["data"] if a["attributes"]["bundleId"] == L["bundle_id"]]
if not apps:
    sys.exit(f"No app with bundle ID {L['bundle_id']} on App Store Connect yet. Create it there first.")
app = apps[0]["id"]
print("app:", apps[0]["attributes"]["name"], app)
if apps[0]["attributes"].get("contentRightsDeclaration") is None:
    patch("apps", app, {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"})

# Name, subtitle, privacy policy, categories, age rating
info = next(i for i in get(f"/v1/apps/{app}/appInfos")["data"]
            if i["attributes"].get("appStoreState") not in ("READY_FOR_SALE", "REPLACED_WITH_NEW_INFO"))["id"]
words = {"name": L["name"], "subtitle": L["subtitle"], "privacyPolicyUrl": L["privacy_url"]}
have = {x["attributes"]["locale"]: x["id"] for x in get(f"/v1/appInfos/{info}/appInfoLocalizations")["data"]}
if LOCALE in have: patch("appInfoLocalizations", have[LOCALE], words)
else: post("appInfoLocalizations", {"locale": LOCALE, **words}, {"appInfo": ref("appInfos", info)})
patch("appInfos", info, relationships={"primaryCategory": ref("appCategories", L["categories"][0]),
                                       "secondaryCategory": ref("appCategories", L["categories"][1])})
none = ["alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
        "medicalOrTreatmentInformation", "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
        "horrorOrFearThemes", "matureOrSuggestiveThemes", "violenceCartoonOrFantasy",
        "violenceRealisticProlongedGraphicOrSadistic", "violenceRealistic"]
no = ["advertising", "gambling", "healthOrWellnessTopics", "lootBox", "messagingAndChat", "parentalControls",
      "ageAssurance", "socialMedia", "unrestrictedWebAccess", "userGeneratedContent"]
rating = get(f"/v1/appInfos/{info}/ageRatingDeclaration")["data"]["id"]
patch("ageRatingDeclarations", rating, {**dict.fromkeys(none, "NONE"), **dict.fromkeys(no, False)})

# The version and its text
versions = get(f"/v1/apps/{app}/appStoreVersions?filter[platform]=MAC_OS&limit=5")["data"]
about = {"versionString": L["version"], "copyright": L["copyright"], "releaseType": "AFTER_APPROVAL"}
editable = [v for v in versions if v["attributes"]["appStoreState"] in
            ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")]
if editable:
    version = editable[0]["id"]
    patch("appStoreVersions", version, about)
else:
    made = post("appStoreVersions", {"platform": "MAC_OS", **about}, {"app": ref("apps", app)})
    if not made: sys.exit("(dry run stops here: the version does not exist yet)")
    version = made["id"]
text = {"description": L["description"], "keywords": L["keywords"], "promotionalText": L["promotional_text"], "supportUrl": L["support_url"]}
have = {x["attributes"]["locale"]: x["id"] for x in get(f"/v1/appStoreVersions/{version}/appStoreVersionLocalizations")["data"]}
if LOCALE in have:
    local = have[LOCALE]
    patch("appStoreVersionLocalizations", local, text)
else:
    made = post("appStoreVersionLocalizations", {"locale": LOCALE, **text}, {"appStoreVersion": ref("appStoreVersions", version)})
    if not made: sys.exit("(dry run stops here: the page text does not exist yet)")
    local = made["id"]

# Pictures
sets = [s for s in get(f"/v1/appStoreVersionLocalizations/{local}/appScreenshotSets")["data"]
        if s["attributes"]["screenshotDisplayType"] == "APP_DESKTOP"]
shots = get(f"/v1/appScreenshotSets/{sets[0]['id']}/appScreenshots")["data"] if sets else []
sums = {s["attributes"].get("sourceFileChecksum") for s in shots}
new = [p for p in PICTURES if hashlib.md5(open(p, "rb").read()).hexdigest() not in sums]
print(f"  pictures: {len(shots)} there, {len(new)} to add")
if new and APPLY:
    holder = sets[0]["id"] if sets else post("appScreenshotSets", {"screenshotDisplayType": "APP_DESKTOP"},
                                             {"appStoreVersionLocalization": ref("appStoreVersionLocalizations", local)})["id"]
    for p in new:
        raw = open(p, "rb").read()
        shot = post("appScreenshots", {"fileName": os.path.basename(p), "fileSize": len(raw)}, {"appScreenshotSet": ref("appScreenshotSets", holder)})
        for op in shot["attributes"]["uploadOperations"]:
            part = raw[op["offset"]:op["offset"] + op["length"]]
            urllib.request.urlopen(urllib.request.Request(op["url"], data=part, method=op["method"],
                                   headers={h["name"]: h["value"] for h in op["requestHeaders"]}), timeout=60).read()
        patch("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(raw).hexdigest()})

# Notes for the reviewer, with the contact already used for the team's other apps
review = call("GET", f"/v1/appStoreVersions/{version}/appStoreReviewDetail").get("data")
contact = {}
if not (review and review["attributes"].get("contactPhone")):
    for other in get("/v1/apps?limit=200")["data"]:
        for v in get(f"/v1/apps/{other['id']}/appStoreVersions?limit=1&include=appStoreReviewDetail").get("included", []):
            a = v["attributes"]
            if v["type"] == "appStoreReviewDetails" and a.get("contactPhone") and not contact:
                contact = {k: a[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")}
        if contact: break
notes = {**contact, "notes": L["review_notes"], "demoAccountRequired": False}
if review: patch("appStoreReviewDetails", review["id"], notes)
else: post("appStoreReviewDetails", notes, {"appStoreVersion": ref("appStoreVersions", version)})

# Price and countries
points = get(f"/v1/apps/{app}/appPricePoints?filter[territory]=USA&limit=200")["data"]
point = next(p["id"] for p in points if p["attributes"]["customerPrice"] == L["price_usd"])
print("  price: $" + L["price_usd"])
now = call("GET", f"/v1/appPriceSchedules/{app}/manualPrices?include=appPricePoint&filter[territory]=USA", absent_ok=True).get("included", [])
if [p["attributes"]["customerPrice"] for p in now if p["type"] == "appPricePoints"] != [L["price_usd"]]:
    post("appPriceSchedules", None, {"app": ref("apps", app), "baseTerritory": ref("territories", "USA"),
                                     "manualPrices": {"data": [{"type": "appPrices", "id": "${price}"}]}},
         [{"type": "appPrices", "id": "${price}", "attributes": {"startDate": None}, "relationships": {"appPricePoint": ref("appPricePoints", point)}}])
places = [t["id"] for t in get("/v1/territories?limit=200")["data"]]
left_out = set(L.get("not_sold_in", []))
if left_out - set(places): sys.exit(f"Not App Store countries: {left_out - set(places)}")
print(f"  countries and regions: {len(places) - len(left_out)} of {len(places)}, without {', '.join(sorted(left_out)) or 'exceptions'}")
# Set once; after that, change the countries on the App Store Connect page.
if not call("GET", f"/v1/apps/{app}/appAvailabilityV2", absent_ok=True).get("data"):
    post("appAvailabilities", {"availableInNewTerritories": True},
         {"app": ref("apps", app), "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": "${%s}" % t} for t in places]}},
         [{"type": "territoryAvailabilities", "id": "${%s}" % t, "attributes": {"available": t not in left_out}, "relationships": {"territory": ref("territories", t)}} for t in places],
         version="v2")

# The newest processed build of this version
builds = [b for b in get(f"/v1/builds?filter[app]={app}&filter[preReleaseVersion.version]={L['version']}&sort=-uploadedDate&limit=5")["data"]
          if b["attributes"]["processingState"] == "VALID"]
if builds:
    print("  build", builds[0]["attributes"]["version"])
    patch("appStoreVersions", version, relationships={"build": ref("builds", builds[0]["id"])})
else:
    print("  no processed build yet; upload it, wait for Apple, then run this again")
print("Written." if APPLY else "Dry run: nothing was changed.", "Not submitted for review.")
