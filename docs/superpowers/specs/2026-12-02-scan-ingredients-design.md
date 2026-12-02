# Scan without ingredients + meal title as header — design

Approved by Severin 2026-12-02 („lgtm"). Repos: app `bellybuddy` (branch `feat/scan-ingredients`), core `bellybuddy-core` (branch `feat/product-ingredients`).

## Why

A scanned product whose Open Food Facts (OFF) entry has no ingredient text (SPAR Budget „Zimt Milchreis", 9100000982830; 2 of 5 found products in prod) fills the title but no ingredients, and „Speichern" stays disabled with no hint. Severin also wants the meal's name as the page header instead of the fixed „Was hast du gegessen?".

## Decisions (Severin)

- When OFF has no ingredient text: fill **typical ingredients** at once, marked „Typische Zutaten – bitte prüfen", plus a button „Zutatenliste fotografieren" whose result replaces them. No wording like „kennt keine Zutaten".
- Sources, in order: (a) an ingredient list a user photographed for this barcode (stored per barcode, for everyone); (b) „ähnliche Produkte": OFF search by the product name, the ingredient texts of similar products condensed by the AI. Not now: writing back to OFF, retailer sites.
- Fix the scan first, the widget runs in parallel.
- Title: a named meal shows its name as the AppBar title (editable there); unnamed shows „Was hast du gegessen?". The separate title line under the AppBar goes.

## Calls made by Claude

- Only AI-read label photos are stored for everyone. Manual edits stay in the user's own meal (one typo must not change the product for all).
- OFF text, when present, always wins (source `off`); label/similar are used only when it is empty.
- The similar estimate is computed once per barcode and stored; the AI is not called on every scan.
- Products OFF doesn't know at all (`found: false`) are unchanged (no name to search by).

## Core

- `products` gets `label_ingredients text[]`, `label_at timestamptz`, `similar_ingredients text[]`, `similar_at timestamptz` (kept across OFF refreshes; a not-found refresh clears them like the rest).
- `product-lookup` answer gains `product.source`: `off` | `photo` | `similar` | `none`. Found row with empty ingredient text → label names if present (`photo`) → stored similar names (`similar`) → else compute: one OFF search (search-a-licious, name, `langs=de`, fields incl. `ingredients_text_de`/`ingredients_text`), up to 5 hits with text (not the same barcode), AI condenses to typical names (new `AiRoute` `product similar`, low effort), store, `similar`; nothing usable / OFF busy / AI error → `[]`, `none`, nothing stored. Names are resolved against the catalogue exactly like today's parsed names.
- New route `product-label`: `POST {"barcode", "imageBase64"}`; consented AI user; per-user throttle 10 / 10 min; image rules as `analyze-meal` (data URL, 5 MB, jpeg/png/webp/gif); barcode must be a found product row (else 404 `unknown_product`). AI reads the printed list (prompt modelled on the OFF text parser: German names, sub-ingredients split, no quantities, keep polyols); none found → 422 `no_list` „Auf dem Foto finde ich keine Zutatenliste. Versuch es mit einem schärferen Foto der Rückseite."; else store `label_ingredients`, answer `{"ingredients": [{"name","ingredientId"}]}`. Logs: kinds and counts only, never barcode/names.

## App

- `ProductPrefill.source` (enum; missing → `off`). `ProductService.readLabel(barcode, imageDataUrl)`.
- Meal tracker state remembers the scanned product's barcode and which ingredients came from it, and whether they are estimated (`similar`/`none`). While estimated, a hint row above the ingredients: „Typische Zutaten – bitte prüfen" (`none`: „Zutaten bitte ergänzen") and a button „Zutatenliste fotografieren" (camera, gallery as fallback like the photo button). The photo's result replaces the product's ingredients (user-added ones stay), hint disappears. Errors show core's German message.
- „Speichern" works as soon as there is an ingredient (unchanged rule).
- AppBar title: `EditableAppBarTitle` in the AppBar; label = meal title, or „Was hast du gegessen?" when unnamed (no pencil then; tapping it still lets you name the meal). Remove the line under the AppBar.

## Out of scope

Writing to OFF, retailer scraping, storing the barcode on the saved meal.
