# Changelog

All notable changes to MyCost (CostTracker) are documented here.
Format: newest version first. Add new entries above the previous one under a heading `## [x.y.z] - YYYY-MM-DD`
using the sections Added / Changed / Fixed / Removed.

## [Unreleased]

### Batch select bar layout
- **Fixed**: on narrower screens the **Move** button in the Select bar wrapped its label onto two lines ("Mov / e"). The buttons now stay on one line (Select All, Done and Move no longer wrap), the "N selected" text shrinks first when space is tight, and spacing and side padding are slightly smaller.
- Files changed: SheetDetailView, CHANGELOG. Not compiled here; build in Xcode.

### Loan merging, manual closure, loan fees, sheet overviews, batch move, group order, calculator keypad
- **Loan merging**: Loans → **Merge**, tick two or more open loans with the same person, cost sheet and direction, then Merge. The result takes the date of the latest loan, the principals and fees added together, and all repayments. One loan entry remains in the sheet (older fee-charge rows are folded into its fee).
- **Loan closure**: loans no longer close or remove their entries by themselves, not even when fully repaid or overpaid. Anything above what is outstanding (or any payment after it is repaid) is recorded as loan interest. Use **Close loan** / **Reopen loan** in the loan screen; closed loans are listed under Settled and stop counting in "Owed to you / You owe". Closing keeps the entries in the sheet. Older settled loans stay settled.
- **Loan fees**: the fee typed on a new loan is stored on the loan entry itself (the Fee feature), not as a separate row. A fee typed on a repayment is stored on the first entry that repayment creates (the repayment, or the interest entry when there is no repayment part), never on both. Loan entries still do not count as spending, but their fee does (Overview, day summary, widget).
- **Sheet overview**: new chart button in a cost sheet's header opens the Overview calendar, day summaries and month graph for that sheet alone.
- **Batch select and move**: **Select** above a sheet's entries; tick entries (or Select All), then **Move** to another sheet. Only sheets that can receive every entry are offered; transfers and loan or savings entries stay.
- **Category groups order**: Settings → Categories → the arrows button lets you drag the groups into your own order, used by the category picker (`categoryGroupOrder`, backward compatible).
- **Calculator keypad**: amounts no longer open Apple's keyboard. The entry amount opens a keypad panel at the bottom (digits, . + − × ÷ ( ) =, delete, Done); Fee, loan amounts and fees, repayments, transfer amount, fee and received, and savings put in/cash out use the same keypad. Initial balance, Worth in and Budget still use the system keyboard.
- Files changed: Helpers, Extras, Loans, CostTrackerApp, SheetDetailView, EntryEditor, HomeView, SettingsView, Store, CHANGELOG (no new files). Not compiled here; build in Xcode.

### Home Screen and Lock Screen widget
- **New widget** (small, medium and lock-screen rectangular): total balance and "Spent in <month>". The medium size also lists up to four sheet balances. It uses the ribbon colour and the same amount text as the app (K for ZMW, and so on).
- **How it works**: the app writes a small summary file (`widget.json`) into an App Group folder whenever data is saved, and asks WidgetKit to reload only when the summary actually changed. The widget reads that file; it never touches `costtracker.json`, photos or icons. Monthly spending follows the Overview rules (graph sheets, no transfers, loan principal or savings moves; fees count).
- **Required one-time project setup** (see the guide): add a Widget Extension target named `MyCostWidget`, add the **App Groups** capability to both targets with the same group, set that group name in `WidgetSnapshot.groupID`, and tick `WidgetShared.swift` for both targets.
- Backup, CSV and stored data are unchanged.
- Files: new `WidgetShared.swift` (both targets), `StoreWidget.swift` (app), `MyCostWidget/MyCostWidget.swift` (widget target); changed `Store.swift` (`save()` calls `writeWidgetSnapshot()`), CHANGELOG. Not compiled here; build in Xcode.

### Foreign-currency cost sheets (first in, first out)
- **Currency per sheet**: New Cost Sheet and Sheet Settings have a **Currency** row (default: the app currency). Pick another one (for example ZAR for a PSN wallet) and the sheet shows its amounts, entries, day totals and balance in that currency. Flow: choose the currency, then the **Initial balance**, then **Opening balance worth** (what it cost in the app currency; optional, and it can be changed later). If left empty, the opening balance takes the rate of the first amount moved in. (`currencyCode`, `initialHomeValue` on a sheet, backward compatible.)
- **Include in totals** switch on every sheet. Off by default for foreign-currency sheets (the money is not cash), on for the others. A sheet that is off keeps its own balance but is left out of group and total balances. Changing a sheet's currency resets the switch to its default. (`includeInTotals`.) Spending in such a sheet still counts in the Chart, Overview and day summary, because those follow the sheet selection, not this switch.
- **Transfers between currencies**: Transfer Between Sheets shows **Received** when the two sheets use different currencies. Type what really left and what really arrived; the rate is worked out and shown (for example 1 ZAR = K1.2883). The receiving entry stores what it cost (`homeAmount`). Two different foreign currencies cannot be linked; go through an app-currency sheet. Transfers between two sheets of the same foreign currency carry their first-in-first-out value across. Editing the amount of the sending half updates the cost of a foreign receiving half.
- **FIFO valuation**: money coming into a foreign sheet (opening balance, transfers in, income) forms lots with the rate it cost; money going out (expenses, fees, transfers out) uses the oldest lots first. Example: R500 at 1.49, spend R448 (448 x 1.49); later R300 at 1.15, spend R250 = 52 x 1.49 + 198 x 1.15. Nothing is stored for this: values are recalculated from the entries, so edits and deletions re-flow correctly. Income with no stated cost uses the latest known rate; spending beyond the lots uses the last rate used.
- **Where the converted values are used**: Chart and PDF report slices and the fee statistics, Overview calendar and graph, the day summary, group and total balances (when the sheet counts in totals). Rows of a foreign sheet show the entry in its own currency and a small line with the equivalent in the app currency. The sheet card shows the equivalent balance, and the second page of the sheet header shows **Worth in <app currency>** instead of loans.
- **Entry form**: in a foreign sheet, income has an optional **Worth in <app currency>** field (what that money cost). Amounts, fee and calculator use the sheet's currency symbol. The Transfer category in the entry form only offers sheets of the same currency; use Transfer Between Sheets across currencies.
- **Limits**: foreign-currency sheets cannot be third-party sheets (or be connected to one), cannot hold loans or savings pots, and entries can only be moved to sheets of the same currency. CSV export writes each sheet's own currency code and amounts; import does not convert.
- Files changed: Models, Store, SheetDetailView, EntryEditor, HomeView, Loans, PieChartView, CostTrackerApp, CHANGELOG. Not compiled here; build in Xcode.

### Search focus, entry from search, date scroller everywhere, initial balance, automatic backup
- **Search**: the search screen now puts the cursor in the search box right away (it opens with a very short delay, because a full-screen cover is not ready for the keyboard the instant it appears).
- **Search results open the entry**: tapping a result opens its cost sheet, expands the entry's day, scrolls to the entry and opens it, instead of stopping at the top of the sheet. (`EntryTarget`, `SheetDetailView(sheetID:focusEntryID:)`.)
- **Date scroller** (same wheels as the entry form, with Date and time / Date / Time tabs) is now used for: New Loan, loan repayments, Savings & Coins **Put in** and **Cash out**, and Transfer Between Sheets. Tap the date row to open or close it. (`DateScroller` in Helpers.swift.)
- **Initial balance**: New Cost Sheet and Sheet Settings have an optional **Initial balance** (calculations like `100+50` work, a minus starts negative). It is added to the sheet's balance, so it flows into the home card, group and total balances, the sheet header and the Overview list. Entries, day totals, charts and the spending calendar are unchanged. (`initialBalance` on a sheet, backward compatible. Not included in CSV export.)
- **Backup**: a full backup is written as `MyCost Backup.json` in the app's Documents folder about every hour while the app is open (and on launch, on return to the app, and when leaving it), plus one dated copy per day in `Backups` (last 14 days). It holds sheets with entries and photos, groups, categories, icons including photo-icon artwork, places and addresses, budget, ribbon colour, currency, charge category, graph selection, loans, presets and savings pots. Settings → **Backup** has Back up now, Share latest backup and **Restore from backup**; restoring replaces everything with the file's contents (a like-for-like copy) and first keeps the current data as `Backups/Before restore.json`. Automatic backups never overwrite a good backup with an empty app.
- **Required one-time project setting** so the folder appears in Files > On My iPhone > MyCost: in the target's Info tab add **Application supports iTunes file sharing** (`UIFileSharingEnabled`) = YES and **Supports opening documents in place** (`LSSupportsOpeningDocumentsInPlace`) = YES. iOS does not allow apps to run on a timer while closed, so backups happen while the app is in use.
- Files changed: Models, Store, Extras, Helpers, HomeView, Loans, SheetDetailView, SettingsView, CostTrackerApp, CHANGELOG. Not compiled here; build in Xcode.

### Calendar follows the graph's sheet selection
- The Overview **calendar** (day amounts and shading) and the **day summary** now draw from the same sheets as the graph: the ones ticked under the chip below the "Spent this month" total (Graph Sheets). Before, the calendar always used every non third-party sheet. The default selection is unchanged, so nothing differs until you change it.
- The Graph Sheets footer now mentions the calendar. Files changed: CostTrackerApp, CHANGELOG. Not compiled here; build in Xcode.

### Day summary in the Overview calendar
- Tap any day in the Overview calendar to open a **summary of that day**: Spent, Income, Net (spent or income) and the entry count, then the day's transactions grouped by cost sheet (each group shows its sheet's net for the day), using the same rows as a sheet.
- It lists exactly what the calendar counts: own sheets only, without transfers between sheets, loan principal and savings moves; a footnote says how many such entries were left out. Fees count as spending, as in the calendar. Days with no entries show "No transactions on this day."
- Files changed: CostTrackerApp, CHANGELOG. Not compiled here; build in Xcode.

### Local categories, tags, transfers from a sheet, charges, places, savings and coins
- **Local categories**: Settings → Categories → edit category → **Available in**. Turn off "All cost sheets" and tick the sheets that should offer the category (at least one). The category picker of any other sheet no longer lists it. Existing categories stay available everywhere. If a sheet is deleted it is removed from those lists; a category that was local to only that sheet becomes available everywhere. The category list shows "Only in N sheets". (`sheetIDs` on a category, backward compatible.)
- **Copy focus**: after you save a new entry (a copy, fork, split or a plain add) the sheet opens that entry's day if it was collapsed and scrolls to the new entry, instead of staying where you were. Editing an existing entry does not scroll.
- **Transfer as a category**: in the entry form's category screen there is now a **Transfer** row (top). Choosing it shows a "To sheet" (expense) or "From sheet" (income) picker and saving creates the linked pair of transfer entries, exactly like Transfer Between Sheets. Only for new entries in ordinary sheets when another ordinary sheet exists. The fee field works with it.
- **Tags**: new **Tags** section in the entry form. Type a tag and tap Add / Return (commas add several at once, `#` is ignored), tap the x to remove one, tap a suggestion from earlier tags. Shown as `#tag` under the entry, searchable, kept by Copy and by presets. Not yet in CSV export/import. (`tags` on an entry, backward compatible.)
- **Charges on transfers and loans**: Transfer Between Sheets has a **Fee** field (paid from the From sheet, stored on the sending entry, so it counts like any entry fee). New Loan has a **Fee** and each repayment has a **Fee**. Loan fees are kept as their own expense entries ("Loan Charge", in the charge category if one is set), so they stay in the sheet when the loan is settled and are removed with the loan or repayment. Entries made from a transfer or loan already showed the fee field when edited; the missing part was when creating them.
- **Places**: the place picker no longer slows down while typing: the list is built once instead of on every keystroke, and the duplicate check behind it is now a single pass. Places now have an **address** and can be **edited** (pencil in the picker, or Settings → Categories & Icons → **Places**, with search and +). Renaming a place updates every entry and preset that used it; changing the address updates the entries at that place. Choosing a place fills the entry's address. Creating a place from the picker opens the same editor. (`placeAddresses`, backward compatible; addresses already on imported entries are shown too.)
- **Presets and the comment**: I could not find where the comment was dropped in the code (it is saved with the preset and loaded into the form), so this is a defensive fix: loading a preset now forces the description field to redraw with the preset's text (a vertical-axis text field can keep showing stale text when set from code), presets also carry tags, and the preset list shows the comment under the name so you can see what will load. If it still happens, tell me the steps (new preset vs. old preset, where you look).
- **Savings & Coins** (new tile in Tools): a *pot* is tied to one cost sheet. **Put in** adds an expense to the sheet marked as savings (not counted as spending in the Overview or Chart, shown as "Savings · pot name"). **Cash out** adds income back, all or part; receiving more than is held (interest, extra coins) records the difference as separate income ("Savings Interest"), which does count as income. Each pot shows put in, cashed out, extra received and held now; history rows can be deleted (their entries go too), and deleting a pot removes its entries. Entries made by a pot cannot be moved. Use one pot per coin jar or savings account; the name cannot be changed after creating it.
- Files changed: Models, Store, Extras, EntryEditor, SheetDetailView, SettingsView, Loans, HomeView, CostTrackerApp, PieChartView, CHANGELOG (no new files, so no project changes). Not compiled here; build in Xcode.

### Swipe actions in search results
- Search results (Wallets → Search) now have the same swipe-left actions as a sheet: Delete, Split, Copy, Fork and Move. Tapping a result still opens its sheet. The forms open on top of the search, which keeps your query, and the results update after a delete or move.
- The actions are now one shared component (`entrySwipeActions` in SheetDetailView.swift) used by both screens, so they stay identical.
- Files changed: SheetDetailView, HomeView, CHANGELOG. Not compiled here; build in Xcode.

### Category picker redesign, category groups
- The category screen in the entry form is now a **grid**: categories grouped under headers (e.g. Miscellaneous, Entertainment), three per row with a round icon and the name underneath, A to Z. Each header has an **eye** button that hides or shows its group. A **Search** bar sits at the bottom (it filters across groups and ignores hidden ones while searching). The top bar has **X** (close), **edit** (opens the category list) and **+** (new category). The selected category shows a check mark; **No category** is a row at the top.
- **Groups**: categories get an optional **Group** (Settings → Categories → edit category → Group, with a menu to reuse an existing group name). Group names are matched case-insensitively. Categories without a group are listed last under "Categories" (or "Other" once groups exist). The Settings category list shows the group under each name. Your existing categories have no group yet, so assign groups to get the layout you want.
- Data is backward compatible (`groupName` on a category).
- Files changed: Models, Store, SettingsView, EntryEditor, CHANGELOG. Not compiled here; build in Xcode.

### Copy entry
- New **Copy** action in the swipe-left row (Delete, Split, Fork, Copy, Move). It opens the new-entry form filled with everything from the original, exactly as it is: amount, fee, date and time, category, place, description, photo, income/expense type and (third-party sheets) the funding account. Nothing is saved until you tap Save, and the original is untouched. The keyboard is not opened automatically for a copy, and the fee is not replaced by the place's last fee.
- Copying a transfer half or a loan entry gives an ordinary entry (the transfer/loan link and marker stay with the original).
- `EntryDraft.prefilled` added. Files changed: SheetDetailView, EntryEditor, CHANGELOG. Not compiled here; build in Xcode.

### Swipe actions: Fork moved, Move to another sheet
- **Fork** is no longer a swipe-right action. Swipe an entry **left** to get Delete, Split, **Fork** and **Move** together. There is no swipe-right action any more.
- **Move**: moves an entry to a different cost sheet, picked from a list of the sheets allowed:
  - A **third-party entry** keeps drawing from the account it is funded by. It can move to another third-party sheet that is connected to that account (funding unchanged), or into that account's own sheet, where it becomes an ordinary entry (the funding link is cleared).
  - An **ordinary entry** can move to any other ordinary sheet, or to a third-party sheet connected to its current sheet (it then draws from the sheet it left, so that sheet's balance does not change).
  - Transfers and entries created by loans cannot be moved (Move is hidden), since they are tied to other records. Move is also hidden when no sheet can receive the entry.
- Store: `moveDestinations(for:from:)` and `moveEntry(_:from:to:)`.
- Files changed: Store, SheetDetailView, CHANGELOG. Not compiled here; build in Xcode.

### Drag-and-drop ordering, graph sheet selection
- **Reorder cost sheets by drag and drop** (Wallets): long-press a sheet card and drag it onto another card. Dragging down lands after the target, dragging up lands before it. Dropping on a card in another group moves the sheet into that group; dropping on a group header moves it to the end of that group (works on collapsed and empty groups). The target card is outlined while dragging. The order is saved as before (the Reorder Sheets screen still works).
- **Reorder entries with the same timestamp**: in a sheet, entries that share the exact same date and time can be long-pressed and dragged onto each other to change their order. Entries at different times are unaffected and stay newest first. Ties are now ordered by their stored order explicitly, and the order is kept (Fork makes such ties).
- **Overview graph sheet selection**: a chip under the "Spent this month" total (e.g. "All sheets") opens **Graph Sheets**, where you tick the sheets the graph draws from (third-party sheets can be included too). The total, the cumulative line and the Average line all use the chosen sheets. Default is every non third-party sheet; new sheets join automatically while the selection equals that default. Saved with the data (`overviewSheetIDs`, backward compatible; deleted sheets are removed from it).
- The graph uses real entries only: transfers between sheets and loan principal/repayments are left out. **Fees and charges are included**: an entry's attached fee counts as spending (also on income entries), and stand-alone charge entries are ordinary expenses. The calendar is unchanged for net amounts and still uses all own sheets.
- Files changed: Store, HomeView, SheetDetailView, CostTrackerApp, CHANGELOG. Not compiled here; build in Xcode.

### Fork entry, inline date scroller
- **Fork**: swipe an entry **right** → Fork (a full swipe works too). Opens a blank new entry that keeps only the original's **date and time**; amount, place, category and description are empty. Useful for several entries made at the same moment.
- **Date scroller**: tapping the date/time button in the entry form no longer opens a separate screen. A wheel picker slides up at the bottom (like the system picker) with **Date and time / Date / Time** tabs, and the entry's date updates live. Tapping the button again, or tapping any field (amount, fee, description), hides it.
- `DateTimeSheet` is no longer used by the entry form (kept in EntryEditor.swift).
- Files changed: EntryEditor, SheetDetailView. Not compiled here; build in Xcode.

### Transaction fees
- **Fee on an entry**: the entry form has an optional **Fee** field (arithmetic such as `2+0.5` works, and the +, −, ×, ÷ keys appear above the keyboard). The fee is stored on the entry (`fee`, backward compatible) instead of as a separate row, so a sheet has one row per transaction. The row shows a small "Fee K2.50" line.
- **Cost**: an entry's real effect is `amount + fee` (`Entry.cost`). Sheet, group and total balances, day totals, third-party wiring, the Overview calendar and graph, and the chart all use it. For income the fee reduces what you receive.
- **Prefill**: a new entry picks up the fee last used at the same place when you choose the place, until you touch the fee field. Presets now store the fee too.
- **Stand-alone charges**: Settings → Transaction charges → **Charge category**. Entries in that category (e.g. a monthly account fee) count as fees in the statistics. They are ordinary entries.
- **Statistics**: Chart has a **Show fees as own slice** switch (on by default). On: attached fees and charge entries form one "Fees" slice in every mode. Off: attached fees stay inside the entry's own slice. A **Fees: K X (Y% of spending)** line shows under the legend and in the PDF report.
- **CSV export**: each entry with a fee also gets a separate expense row (category = the charge category, or "Transaction charges"; comment "Charge: …"; same date, sheet and place), and the export count includes these rows. The amount row itself is exported without the fee. Import is unchanged, so these rows come back as ordinary entries.
- Splitting keeps the fee on the original entry. The receiving half of a transfer has no fee field. Search also matches the fee amount.
- Deleting the charge category clears the setting.
- Files changed: Models, Store, Extras, EntryEditor, SheetDetailView, PieChartView, SettingsView, CostTrackerApp.
- Not compiled here; build in Xcode.

### Overview screen
- The **Overview** tab now shows a spending **calendar** and a **month graph** (it was a placeholder).
- **Calendar**: month grid with arrows to change month. Each day shows **one net amount** (expenses minus income for that day), so every cell has the same size. Net spending shows as a plain amount and shades the day from dim to bright purple; a day where income beat spending shows in green with a `+`. Day cells are true squares (height follows width) with smaller type so they stay square. Today is bold; future days are dimmed with an outline. Amounts are compact (K for thousands).
- **Graph**: "Spent this month" total with a cumulative purple line and shaded area up to today, a dashed **Average** line (average of up to the three previous months), and a dot at the latest day. Changes with the month chosen in the calendar.
- **Cost Sheets** list under the graph shows each sheet's balance (third-party sheets left out).
- Spending excludes third-party sheets, transfers between sheets and loan principal/repayment entries (loan interest is counted).
- Files changed: CostTrackerApp. Not compiled here; build in Xcode.

### Tools tiles, ribbon colour
- **Tools → Ribbon**: new tile that opens Ribbon Color (live preview, 10 swatches, custom colour picker, Reset to default pink). The chosen colour replaces the pink on every ribbon: page heroes, Wallets and sheet headers, and the navigation bars of all sheets and screens. It is saved with the data (`ribbonHex`, backward compatible) and mirrored in UserDefaults so `Theme.heroGradient` can read it anywhere.
- `Theme.heroGradient` is now computed: a lighter tint of the chosen colour fading into the colour itself; with no custom colour it is exactly the original pink.
- **Tools tiles are more compact** (about six per screen, like the reference): 56 pt icon, smaller title and subtitle, 12 pt gaps, 28 pt corners. Subtitles reserve three lines so all tiles are the same height and no text is cut off.
- Settings tile subtitle shortened (the ribbon colour now lives in its own tile).
- Files changed: Helpers, Store, CostTrackerApp.

### Icon size, category search, search screen
- Entry icons are now one size (28 pt) for every row, with or without a circle, so they sit in proportion to the text (they were 34 pt in No background mode). The amount column keeps a minimum width so categories line up.
- **Settings → Categories** are listed alphabetically and can be searched.
- **Search on Wallets** opens its own full screen (search field, results, tap a result to open its sheet) instead of a bar under the ribbon.

### Sheet icon without background, loan labels, loan interest
- **No background** switch in Sheet Settings → Icon: the home card shows the icon directly, drawn in the sheet's icon colour, with no rounded tile or shadow (`iconNoBackground`, backward compatible). It also applies to the entries of that sheet (and its search results): category, transfer, loan and interest icons are drawn directly in their colour, with no circle (`CategoryBadge.noBackground`, `EntryRow.noBackground`).
- Loan entries show **Pending Loan** (amber loan icon) instead of "Uncategorized". The "Transfer · Loan" line is no longer shown; it was only an internal marker used to recognise loan entries.
- **Loan settled**: when a loan is fully repaid, the original loan entry and its repayment entries are removed from the sheet (they cancel out). The loan stays in Loans → Settled with its history.
- **Loan interest**: a repayment may exceed what is outstanding. The extra is recorded as a separate **Loan Interest** entry (income when you lent, expense when you borrowed), shown on the loan as Interest and on the repayment row. Interest entries stay in the sheet.
- Deleting a repayment from a settled loan reopens it and restores the original and remaining repayment entries. Deleting a loan also removes its interest entries.
- Data is backward compatible (`interest`, `interestEntryID` on repayments).
- With No background on, entry icons are larger (34 pt instead of 24), the category name starts in an aligned column after the amount, and full-colour photo icons show in their own colours, like the reference app.
- **Categories**: Edit Category → Icon has its own **No background** switch (`iconNoBackground` on the category, backward compatible). The badge in the editor, the category list, the category picker and every entry row then show the icon directly, with no circle; the icon grid in the editor shows the selection as an outline instead of filling the tile. A category switch or the sheet switch is enough for an entry to use the direct style.
- **Icon library** shows icons directly, without grey tiles (picker grids keep tiles so the selection stays visible).
- Files changed: Models, Store, Helpers, HomeView, SheetDetailView, SettingsView, Extras, Loans.

### Photo icons, sheet icon colour, collapsible days
- **Photo icon crop**: choosing a photo opens a Crop Photo screen (drag, pinch or slider to zoom) so the square is exactly what you frame. Photo orientation is now baked in, which fixes images sitting off-centre; stored size is 192 px (was 128).
- **Photo style** when adding a photo icon: Original, **No background** (white becomes transparent, colours kept) or **Single color** (only the shape is kept and takes the colour of the badge/tile; stored as a template image, `template`, backward compatible). This is a transparent PNG, not a vector SVG.
- **Sheet icon colour**: Sheet Settings → Icon color (10 swatches plus custom picker); the home card tile uses it (`iconColorHex`, backward compatible). The icon is also slightly larger inside the tile.
- **Collapsible dates** in a cost sheet: tap a date header to hide or show its entries; the day balance stays visible.

### Transfers, split, entry ribbon
- Zero balances no longer show "-0.00" (sheet, group, hero and daily totals, reports).
- **Inter-account transfer**: Add menu → Transfer Between Sheets. Choose From, To, amount, date, description; creates an expense in the From sheet and an income in the To sheet, each showing "Transfer · other sheet". Third-party sheets are not offered.
- Transfer entries are labelled **Transfer** (with a transfer icon) instead of Uncategorized, and are left out of the Chart since they are not spending.
- The two halves of a transfer are linked: deleting one deletes the other, and editing the amount, date or description of one updates the other. Transfers cannot be split. Transfers made before this change are not linked (`transferID`, backward compatible).
- **Split entry**: swipe an entry left → Split. Opens the entry form as if new (type, place, category and date prefilled; amount and description empty). Saving adds the new entry and deducts its amount from the original, e.g. K50 "Tickets" + split K25 "Marie's ticket" → K25 "Tickets" and K25 "Marie's ticket". The amount must be below the original.
- Entry form: tapping the Expense/Income title switches type directly. The ribbon is red for expense and green for income.

### Bottom tab bar and Budget
- Native `TabView` bar (Liquid Glass floating bar on iOS 26): **Overview**, **Wallets** (the existing home, opens first), **Budget**, **Tools**. Overview and Tools are placeholders for now.
- Budget page (from the Budgeter prototype): donut of expenses against what is left to spend, Income and Expenses pills, Expense/Income add form, entry list with remove, and Clear all (with confirmation). Uses the app currency and is saved with the rest of the data (`budget`, backward compatible).

### Third-party sheets
- Sheet Settings and New Cost Sheet have a **Third-party money** toggle (changeable any time) with a multi-select of connected sheets.
- Entries in a third-party sheet ask for the funding account (expense) or receiving account (income). The amount is wired into that sheet's balance; the entry shows only in the third-party sheet.
- Third-party sheets are excluded from group and total balances to avoid double counting. Turning the toggle off makes it a normal sheet again and stops its wiring.
- Data is backward compatible (`isThirdParty`, `linkedSheetIDs`, `fundingSheetID`).

### App-wide reskin
- Every page now shares the home design: pink gradient ribbon with spaced uppercase titles and white buttons, themed dark/light body, slate card rows (`themedNav` / `themedBar` in Helpers.swift).
- Sheet detail has the hero header (name, entry count, balance, back/add/settings circles) and date headers with green/red day balances.
- Chart, Settings (currency, groups, categories, icons, CSV import/export), entry editor, place picker, sheet settings, new/reorder/rename sheets all use the new look. The PDF report stays white for printing.

### Home redesign
- Hero header on a pink gradient: title, sheet count, large balance and caption, with Add and Chart buttons on the left and Settings and Search on the right.
- Hero pages swipe through balances: all sheets, then each group (and Ungrouped). Dots show the current page.
- Groups are collapsible (chevron); the group balance is green when positive and red when negative.
- Sheets are full-width cards with name, balance, entry count and a large rounded icon tile; pick the icon in Sheet Settings (default: document).
- The Chart is no longer a tab; it opens from the hero button. Add button menu also holds Reorder Sheets.
- Colours adapt to dark and light mode (`Theme` in Helpers.swift).

### Balance sign
- Sheet, group and daily totals now show a balance (income minus expenses): income above expenses is positive, expenses above income is negative. Charts and PDF reports still total spending.

### CSV import and export
- Settings → Data: **Import from CSV** and **Export to CSV**.
- Import wizard like the reference app: Step 1 column mapping (Category, Cost sheet, Date and time or split Date/Time, Amount or split Expenses/Income, Currency, plus Place, Comment, Transfer, Address; columns auto-detected), Step 2 cost sheet matching, Step 3 category matching, then a Results screen (imported/skipped) with Save or Cancel. Nothing is changed until Save.
- Unmatched sheets/categories are created automatically; existing ones with the same name are pre-selected.
- Export writes Date and time, Cost sheet, Amount (Income), Amount (Expenses), Currency, Transfer, Category, Comment, Place, Address for the chosen sheets, and can be re-imported.
- Entries now keep optional Transfer and Address values (searchable, not shown in the editor).

### Entry and sheet controls
- Place is optional; missing places display as a dash in rows and chart/report breakdowns.
- Tap the Expense/Income title to switch transaction type.
- Currency amounts and entry currency labels use symbols, including K for ZMW and R for ZAR; PDF and currency preview share formatting.
- Home toolbar has Reorder Sheets; drag handles reorder within each group and persist the result.


### Fixed
- Replaced automatic Label layouts in transaction metadata with explicit icon/text stacks so list button styling cannot hide time or stretch the row.
- Transaction rows keep their natural content height; descriptions wrap without excess vertical space.


### Transaction list layout
- Amount and category lead each row, with red expenses and green income.
- Time and place appear once below, followed by description.
- Entries are grouped by date with daily cost totals in section headers.
- Search results share the same transaction row layout.


### Changed
- Transaction form contains only amount, place, category, date/time, photo, description, and expense/income type.
- Searchable place selection with explicit custom-place creation, saved independently of transactions.
- Removed title field; existing titles migrate into descriptions.
- Expense amounts increase cost totals; income reduces them, preserving existing signed totals and reports.
- Photos are resized, compressed, and persisted with transactions.


## [1.0.0] - 2026-10-26

Baseline: the initial full-featured state of the app. A SwiftUI iOS app for tracking costs in cost sheets, with local persistence, charts and PDF reports.

### App structure
- Two-tab root (`TabView`): **Sheets** (home) and **Chart** (pie chart). The app opens on the Sheets tab.
- Single shared `Store` (`ObservableObject`) injected via the environment into every view.
- Data is saved when the app leaves the active scene phase.

### Home screen (Sheets tab)
- Title area shows "Cost Sheets" with a live sheet count (singular/plural aware).
- Cost sheets are displayed as **tiles** in an adaptive grid; each tile shows a document icon, name (up to 2 lines), entry count and total.
- Sheets are organised into **groups**, shown in the order defined in Settings. Each group has a header with its name and "Total balance"; groups with no sheets show a hint that a sheet can be moved there from its own settings.
- Sheets without a group appear under "Ungrouped" (or "Sheets" when no groups exist), with their combined total.
- Empty state with a "New Cost Sheet" button when there are no sheets or groups.
- "+" button creates a new cost sheet (name, optional group).
- Long-press a tile for a context menu: **Rename** and **Delete** (delete asks for confirmation; all entries are removed with the sheet).
- Tapping a tile opens the sheet detail screen.
- Settings (gear) button opens Settings as a sheet.
- **Search** (magnifier / search field) searches **entries** across all sheets by title, place, note, category name, sheet name and amount. Results are listed newest first with category badge, sheet name, date, place and amount; tapping a result opens its sheet. A no-results state is shown when nothing matches.

### Cost sheets
- Each sheet has a name, optional group, and a list of entries; the total is the sum of entry amounts (refunds/credits as negatives reduce it).
- **Sheet detail screen**: large monospaced total card, list of entries sorted newest first, empty-state hint, "+" to add an entry, swipe-to-delete entries, tap an entry to edit.
- **Sheet settings** (gear in sheet detail): rename the sheet and choose which group it belongs to (or None). The sheet then appears in that group on the home page. A note explains that groups are created in the main Settings.
- "Sheet not found" placeholder if a sheet no longer exists.

### Entries
- Fields: title (required), amount (required), category (optional), place, date (date picker), note (multi-line, 1–5 lines).
- Amount accepts both locale decimal separators (`.` and `,`); minus sign for refunds or credits; currency code shown next to the field.
- Place field with tappable suggestion chips drawn from previously used places (filtered as you type, up to 8).
- Keyboard handling: Next/Done submit labels and a "Done" toolbar button above the keyboard; interactive scroll-to-dismiss.
- Save is disabled until a title and a valid amount are entered. New vs. Edit titles.
- Entry rows show category badge, title, date and place, and amount.

### Groups (Settings)
- Groups are created, renamed, deleted and **reordered** in Settings → Cost Sheet Groups (tap to rename, swipe to delete, Edit + drag to reorder, "+" to add). Each row shows how many sheets it contains.
- The group order is the order shown on the home page.
- Deleting a group keeps its sheets; they become ungrouped.

### Settings
- **Default currency**: searchable list of all common ISO currencies (code and localized name), live preview, checkmark on the current one; applies to every amount and to PDF reports. Defaults to the device locale's currency.
- **Cost Sheet Groups**: see above.
- **Categories**: list with badge and name, swipe to delete (entries using it become uncategorized), "+" to add, tap to edit.
- **Category editor**: name, colour (10 swatches plus a custom colour picker), and icon chosen from the icon library with a live badge preview; can add a new icon directly from the editor.
- **Icon library**: grid of icons with names, "+" to add, long-press to delete (categories using it fall back to the default tag icon).
- **Add icon**: three types — SF Symbol (validated by name with preview), Emoji (one character), Photo (picked from the photo library, cropped to a square and resized to 128 px, stored as PNG); optional name.

### Defaults
- First launch seeds 16 SF Symbol icons (Food, Coffee, Transport, Fuel, Home, Shopping, Health, Travel, Fun, Bills, Gifts, Education, Pets, Work, Phone, Other) and 7 categories (Food, Transport, Home, Shopping, Bills, Health, Other) with preset colours.

### Chart tab
- Donut chart (Swift Charts `SectorMark`) with the total in the centre.
- Slice by **Category**, **Place** or **Sheet** (segmented control).
- Only positive totals are charted; legend lists each slice with colour, label, amount and percentage.
- Filters (collapsible) for Cost Sheets, Categories (including Uncategorized) and Places, each with Select All / Clear and an included/total counter. Filters store exclusions so new items are included by default; the place list reflects the selected sheets.
- Responsive layout: side-by-side chart and filters on wide screens, stacked on narrow ones.
- Empty state when nothing can be charted.
- **Generate PDF Report**: A4 report with title, breakdown mode, date, donut chart, up to 14 legend rows (remaining rows summarised as "+ N more"), total, and a footer listing the active filters. Rendered with `ImageRenderer`, previewed in-app with PDFKit and shareable via the share sheet.

### Persistence and data
- All data (sheets, groups, categories, icons, currency) is stored as JSON in the Documents directory (`costtracker.json`), auto-saved 0.5 s after any change and on leaving the foreground.
- Photo icons are stored as PNG files in an `icons` folder in Documents and cached in memory.

### Shared components and helpers
- `CategoryBadge` (coloured circle with icon), `IconGlyph` (symbol / emoji / image), `IconTile`, `NameEditorView` (reusable name prompt for rename/create), `keyboardDoneToolbar`, hex colour conversion, string trimming.
