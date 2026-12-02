# Scan without ingredients + meal title header — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax.

**Goal:** A scanned product without OFF ingredient text arrives with typical ingredients (or a user-photographed label list) and can be saved; the meal's name is the page header.

**Architecture:** Core `product-lookup` falls back to stored label names, then to an AI summary of similar OFF products (stored per barcode); a new core route `product-label` reads a photographed list and stores it. The app shows a hint + photo button for estimated ingredients and moves the title into the AppBar.

**Tech Stack:** Core: FastAPI, SQLAlchemy text SQL, Alembic, pytest, `app.ai.call_claude`. App: Flutter, Riverpod 3, flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-02-scan-ingredients-design.md` (app repo).

## Global Constraints

- Core worktree `/Users/sevi/projects/bellybuddy-core-scan-wt` (branch `feat/product-ingredients`); app worktree `/Users/sevi/projects/bellybuddy/.worktrees/scan-ingredients` (branch `feat/scan-ingredients`).
- Core: follow the repo's own conventions (read `CLAUDE.md`/`AGENTS.md`/README there, the lint/format/test commands it names, migration style of `0024_products.py`/`0029_off_vocabulary.py`). Logs never contain a barcode, a product name, a term or ingredient text — kinds and counts only. German user-facing error texts.
- App: `CLAUDE.md` design-system rules (AppTheme/AppConstants only), German UI, `dart format`, `flutter analyze` zero issues.
- Conventional commits ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. App worktree: run format+analyze yourself, then `git commit --no-verify`. Never commit `google-services.json` / `GoogleService-Info.plist`.
- No compat shims beyond: app treats a missing `source` as `off`.

## Review Focus

1. A found product whose OFF text is empty and whose OFF search fails (busy/unavailable) → answer `ingredients: []`, `source: none`, 200, nothing stored, OFF throttle not charged to the user.
2. The same barcode looked up twice → the AI summary runs once (second answer from the stored names).
3. An OFF refresh of a row with label/similar names keeps them; a refresh that turns the row not-found clears them.
4. `product-label` with a photo showing no list → 422 `no_list`, nothing stored; unknown barcode → 404.
5. App: replacing estimated ingredients with the label result keeps ingredients the user added by hand and removes only the product's ones.

---

### Task C1 (core): similar-products fallback in `product-lookup`

**Files:** new migration `backend/migrations/versions/0037_product_label_similar.py`; `backend/app/off.py`; `backend/app/domain/off_ingredients.py`; `backend/app/ai.py` (route); `backend/app/routes/product_lookup.py`; tests under `backend/tests/` (routes, domain, db) + OFF search fixture.

**Interfaces (produces):**
- Columns `products.label_ingredients text[] null`, `label_at timestamptz null`, `similar_ingredients text[] null`, `similar_at timestamptz null`. `_UPSERT_FOUND` keeps them; `_UPSERT_NOT_FOUND` nulls them.
- `async def similar_ingredient_texts(name: str, barcode: str) -> list[str] | OffBusy | OffUnavailable` in `off.py`: one search-a-licious call (same base as `search_products`, `langs=de`, fields `code,product_name,product_name_de,ingredients_text_de,ingredients_text`), counts against the global OFF search budget, returns up to 5 non-empty texts (German text preferred) of hits other than `barcode`, each cut to `MAX_TEXT_LENGTH`.
- `async def similar_with_ai(name: str, brand: str | None, texts: Sequence[str], shared: Sequence[str]) -> list[str] | None` in `off_ingredients.py`: `AiRoute("product similar", "low", 8_000)`; system prompt: from the ingredient lists of similar products, list the ingredients this product most likely contains (those in most lists), German, same naming rules as the OFF text parser (reuse its rules text), no quantities; output = list of names; result through `clean_names`; `None` on AI error or empty.
- `product-lookup` answer: `product.source` ∈ `off|photo|similar|none` (rule order per spec). Similar names are resolved like parsed names (`resolve_ingredients`, shared rows inserted with FODMAP flags as today's AI path).

- [ ] Tests first: source per case (OFF text → `off`; empty text + label → `photo`; empty + stored similar → `similar`, no OFF/AI call; empty + nothing → search+AI called once, stored, `similar`; search busy/unavailable or AI error → `[]`, `none`, nothing stored); refresh keeps/clears columns; logs contain no barcode/name. Run, see fail.
- [ ] Implement; full core test suite + lint/format/type check green.
- [ ] Commit `feat(products): typical ingredients from similar products when OFF has none`.

### Task C2 (core): `product-label` route

**Files:** `backend/app/routes/product_label.py` (new, registered like the others), `backend/app/domain/off_ingredients.py` (`label_with_ai`), `backend/app/ai.py` (`AiRoute("product label", "low", 8_000)`), tests.

**Interfaces (produces):** `POST /product-label` `{"barcode": str, "imageBase64": str}` → 200 `{"ingredients": [{"name","ingredientId"}]}`; errors: 400 `bad_request` / `invalid_barcode` / image errors as `analyze-meal` (reuse its pattern + size constants, don't copy them); 404 `unknown_product` „Dieses Produkt kenne ich noch nicht."; 422 `no_list` (text in spec); 429 `throttled` (10 / 10 min per user, `Throttle`); AI failure 502 with a German message like analyze-meal's. Dependency `capped_consented_ai_user`. Stores `label_ingredients`, `label_at = now()` only for a found row.

- [ ] Tests first (each status above, storage, next lookup answers `photo`), see fail; implement; suite + lint green.
- [ ] Commit `feat(products): read a photographed ingredient list for a barcode`.

### Task A1 (app): estimated ingredients + label photo

**Files:** `lib/models/product.dart`, `lib/services/product_service.dart`, `lib/providers/meal_tracker_provider.dart`, meal tracker widgets (new small `widgets/product_ingredients_hint.dart`), `meal_tracker_screen.dart`, tests (`test/services/product_service_test.dart`, provider + screen tests).

**Interfaces (produces):** `enum ProductIngredientSource { off, photo, similar, none }` on `ProductPrefill.source` (parsed from `product.source`, unknown/missing → `off`). `Future<List<ProductIngredient>> ProductService.readLabel(String barcode, String imageDataUrl)` calling function `product-label` (same error handling as `lookup`). State: `productBarcode` (String?), `productIngredientNames` (List<String>), `ingredientsEstimated` (bool), set by `applyProduct` (estimated = source similar/none); `applyLabel(List<ProductIngredient>)` removes the product's names from `ingredients`, adds the label names, sets estimated false. Hint widget: text „Typische Zutaten – bitte prüfen" (`none`: „Zutaten bitte ergänzen"), button „Zutatenliste fotografieren" (camera icon); image capture through the same picker/compression path the meal photo uses (data URL as `analyze-meal`); busy state while reading; errors as SnackBar with core's message.

- [ ] Tests first (parse source incl. missing; applyProduct flags; applyLabel keeps user-added; hint shown only while estimated; save enabled with estimated ingredients), see fail; implement; `flutter test test/services test/providers test/screens/trackers` green.
- [ ] Commit `feat(scan): typical ingredients and label photo when a product has no list`.

### Task A2 (app): meal title as AppBar title

**Files:** `lib/screens/trackers/meal/meal_tracker_screen.dart`, `lib/widgets/common/editable_app_bar_title.dart` (if a placeholder-without-pencil mode is needed), tests.

**Interfaces:** `TrackerScreenScaffold(titleWidget: EditableAppBarTitle(...))`; label = `state.title` unless default, else `MealTrackerScreen.appBarTitle` („Was hast du gegessen?") without pencil; tapping edits; locked state ignores taps as today; the line under the AppBar removed; title sheet at save unchanged.

- [ ] Tests first (named → name in AppBar, no second title line; unnamed → question; edit in AppBar updates state), see fail; implement; tests green.
- [ ] Commit `feat(meal): the meal's name is the page title`.
