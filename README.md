# Handmade Under the Stars — Business Manager (prototype)

## Included
- Materials and supply records with purchase quantity, pre-tax cost, separately recorded tax, and on-hand stock.
- Product catalogue for crochet, baking and other products.
- Recipe/design components and estimated material costing.
- Production batches that deduct materials and add finished stock.
- Individual-item or quantity-based inventory tracking.
- Sales that deduct finished stock and record sales tax separately.
- Stock adjustments, recent movement history, JSON export and restore.
- Mobile-first interface and PWA service worker for offline app-shell caching.

## Important prototype notes
- Data is stored in the browser's local storage on the device. Clearing browser data can erase it.
- Export JSON backups regularly. For a cloud copy, upload the exported file manually to private cloud storage.
- This prototype does not sync automatically between devices.
- This prototype is not a bookkeeping or tax-filing system.
- Product component quantities are per finished item for crochet/other products. For baking, enter ingredient quantities for the whole recipe batch and set the batch yield.
- For a baking production record, the quantity field means number of recipe batches; finished inventory is batch count × recipe yield.
- Material costing uses pre-tax purchase cost divided by purchase quantity. Tax is stored separately and excluded from unit cost.
- PWA installation and offline caching require HTTPS hosting (for example, GitHub Pages). Opening index.html directly works for testing but does not enable installable PWA behavior.
- Before relying on it for business records, test calculations and keep independent backups.

## Free deployment outline
1. Create a private GitHub repository (or another suitable HTTPS static host).
2. Upload `index.html`, `manifest.webmanifest`, and `sw.js`.
3. Enable GitHub Pages for the repository.
4. Open the HTTPS URL in Chrome on Android.
5. Use Chrome's menu → Install app / Add to Home screen (wording varies).
6. Export a backup regularly and upload it to your private cloud drive.

## Next development steps
1. Add supplier records and purchase transactions that automatically increase material stock.
2. Add batch-level inventory depletion (currently stock deductions are FIFO by stored batch).
3. Add editing/deleting safeguards and undo for transactions.
4. Add market records and detailed profitability reports.
5. Add encrypted backup and optional authenticated cloud sync if a suitable free service is selected.


## PWA installability update
The manifest now includes 192×192 and 512×512 PNG icons (including a maskable icon), and the service worker cache version has been incremented. Upload/replace the updated `manifest.webmanifest` and `sw.js` files and upload the new `icons/` folder to the same repository root. Keep the existing `index.html` and your browser's local app data.

The three PNG icon files are in the repository root so they can be uploaded individually from the GitHub mobile website.


## Version 0.2 — Purchasing & suppliers
- Supplier directory with contact fields and notes.
- Purchase records with date, material, quantity, supplier, pre-tax subtotal, separate tax, receipt reference, payment method and notes.
- Purchases automatically increase the selected material's on-hand stock.
- Material unit costing uses a weighted average of the opening purchase and recorded subsequent purchases; purchase history retains each recorded price.
- Materials with purchase history cannot be deleted, protecting historical records.
- Existing local data is migrated in place when the updated app loads. Export a backup before updating as a precaution.


## Version 0.2.1 bug fix
Fixed the material save function: it now retrieves the existing material record before preserving opening quantity and opening cost. This removes the undefined-variable error that prevented new materials from saving.
