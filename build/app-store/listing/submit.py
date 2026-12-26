"""Send the version on the App Store page to Apple for review.

    python3 submit.py            check that it is ready
    python3 submit.py --submit   submit it

Run listing.py --apply first; it attaches the build. It goes on sale as soon
as Apple approves it unless the page says otherwise.
"""
import contextlib, io, os, sys

# Reuse listing.py's sign-in and requests, not the part that writes the page.
FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "listing.py")
with contextlib.redirect_stdout(io.StringIO()):
    exec(open(FILE, encoding="utf-8").read().split("def patch(")[0].replace("__file__", repr(FILE)))

app = get(f"/v1/apps?filter[bundleId]={L['bundle_id']}")["data"][0]["id"]
found = get(f"/v1/apps/{app}/appStoreVersions?filter[platform]=MAC_OS&filter[versionString]={L['version']}&include=build")
version = found["data"][0]
state = version["attributes"]["appStoreState"]
build = next((b["attributes"] for b in found.get("included", []) if b["type"] == "builds"), None)
print("version", version["attributes"]["versionString"], state, version["attributes"]["releaseType"])
print("build", build and (build["version"], build["processingState"], "uses its own encryption:", build["usesNonExemptEncryption"]))
if state not in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
    sys.exit("Not in a state that can be submitted.")
if not build or build["processingState"] != "VALID":
    sys.exit("No processed build is attached yet.")
if "--submit" not in sys.argv:
    sys.exit("Ready. Nothing was submitted.")

waiting = [r for r in get(f"/v1/reviewSubmissions?filter[app]={app}&filter[platform]=MAC_OS&filter[state]=READY_FOR_REVIEW")["data"]]
sub = waiting[0] if waiting else call("POST", "/v1/reviewSubmissions", {"data": {
    "type": "reviewSubmissions", "attributes": {"platform": "MAC_OS"}, "relationships": {"app": ref("apps", app)}}})["data"]
if not get(f"/v1/reviewSubmissions/{sub['id']}/items")["data"]:
    call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": ref("reviewSubmissions", sub["id"]), "appStoreVersion": ref("appStoreVersions", version["id"])}}})
done = call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})
print("Submitted:", done["data"]["attributes"]["state"], done["data"]["attributes"].get("submittedDate"))
