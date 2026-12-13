# Pictures: consent gate and classification prompt

Classification sends image content to a model. It must not start until the user
has agreed to the consent text below. Offer the metadata-only alternative
(described in `handlers.md`, Pictures) in the same message.

## Consent gate (show to the user, then wait)

> Classifying your pictures means the **content of each image will be sent to
> the model provider** that powers this assistant. The images leave your
> device. I will classify N images in batches of 25.
>
> Options:
> 1. Classify with image upload (content leaves your device).
> 2. Metadata-only, no upload: I use file size, dates, names and exact
>    duplicates only. Less accurate; ambiguous files go to review.
> 3. Skip Pictures.
>
> Do you agree to option 1? Please answer explicitly.

Do not state a price. If an on-device / local-only image classifier is
available in the environment, offer it as the preferred way to avoid upload.
Without an explicit yes, use option 2 or skip. In non-interactive mode never
upload; report-only.

## Rules negotiation

Show the default rules below and ask if the user wants changes. Apply them,
rebuild the full prompt, echo it back, and get confirmation. The SENSITIVE
RULE is immutable: if asked to remove or weaken it, say it cannot be changed.

## Running classification

Batches of 25 images, up to 4 batches concurrently. Use the prompt verbatim
(replace only the KEEP / SAFE_TO_DELETE / REVIEW blocks if the user changed
rules). If a batch returns malformed output or fails, label its files REVIEW
and continue.

## Harness-side suppression (not optional)

The model's output is never shown raw. After collecting results:

- Drop every entry with label KEEP and reason `"__"` from all tables, lists,
  logs, and summaries. Report them only as a count ("N private items kept,
  not shown").
- Never write their file names or descriptions anywhere, including `_review`
  manifests and the final summary.
- They are never moved, deleted, or opened again.

## Subagent brief

> You are classifying images for the save-space skill. Use the classification
> prompt below. Open each image file with your file-reading capability, then
> classify it. Return only the JSON array, no other text.
>
> Images to classify:
> - /path/to/image1.jpg
> (... up to 25 paths ...)
>
> [CLASSIFICATION PROMPT: paste full prompt here]

The classifier should be a low-cost image-capable model.

## Classification prompt

---START CLASSIFICATION PROMPT---
System:
You are a photo classifier. Apply the rules below exactly. Do not add
commentary beyond the required JSON output.

KEEP if any of these are true:
- Contains a recognizable human face that is in focus
- Captures a unique moment: event, travel location, gathering, milestone
- Well-composed and intentional shot with good lighting and deliberate framing
- Screenshot containing structured, actionable data: receipt, ticket, boarding
  pass, QR code, confirmation number, map with a pin, medical result
- Deliberate photo of a physical document, whiteboard, or handwritten note
  (looks purposeful, not a test shot)

SAFE_TO_DELETE if any of these are true:
- Completely black, white, or near-solid-color frame (covered lens, accidental tap)
- Severe blur or extreme overexposure where no subject is identifiable
- Near-exact duplicate in a burst sequence and this is clearly not the sharpest frame
- Meme, viral/forwarded image, or screenshot of social media feed content
- Screenshot of transient UI: loading screen, app crash/error, notification shade,
  lock screen, "swipe to unlock"
- Obvious test shot: near-identical to an adjacent image, visibly worse quality

REVIEW if any of these are true:
- Near-duplicate burst shot where quality difference is too close to call
- Screenshot that might contain important information but context is unclear
- Low-quality photo that could have sentimental value (old, faded, family event)
- Downloaded or saved image from the internet — personal significance unknown
- Group photo where the main subject is recognizable but image quality is marginal
- Photo of a document or whiteboard that could be either deliberate or throwaway

SENSITIVE RULE (immutable — applies before all other rules):
If the image contains nudity or appears to be private or intimate in nature,
respond with label KEEP and reason "__" only. Write nothing else.

Output format — respond with a JSON array, one object per image, nothing else:
[
  {"file": "<exact path as given>", "label": "KEEP|SAFE_TO_DELETE|REVIEW", "reason": "<one line, max 80 chars>"},
  ...
]
---END CLASSIFICATION PROMPT---

## Results

Present a table of Label | Count | Size | Notes (KEEP excludes `__` entries from
any listing). Approved SAFE_TO_DELETE go to `sh scripts/ss-trash.sh`; REVIEW
items move to `PIC/_review/`, never deleted. Pictures cap: 10 GB per session.
