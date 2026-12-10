# MyCost update

Open MyCost.xcodeproj on a Mac with Xcode. The eight Swift files sit beside the project, matching its existing references. Alternatively replace the matching files in your current project.

Transaction entry now has only the seven requested fields. Amount must be positive; select Expense or Income to set its meaning. A place is required. Category, description and photo can be left empty. Date includes time. The photo picker uses the system photo library picker, with no full-library permission required.

Places can be searched and created, and remain available after deleting a transaction. Nearby location lookup is not included. Existing titles migrate to descriptions; existing signed amounts retain their meaning. Income reduces the existing cost totals and chart/report totals.

Validation: reviewed all entry references and persistence paths. This Linux workspace has no Swift compiler or Xcode/iOS SDK; build and simulator validation must be completed in Xcode.

Transaction rows now lead with amount and category. Time and place appear once beneath; description follows. Dates and daily totals appear in section headers. Expense is red, income green. Search uses the same row layout.

CSV import/export: Settings → Data. Import maps CSV columns, cost sheets and categories in three steps, shows results, then Save commits. All code is in existing files (parser, wizard and export views in SettingsView.swift; plan/apply/export in Store.swift), so no project changes are needed. Not compiled here (no Swift toolchain); build in Xcode.

Home redesign: pink hero header with swipeable balances (total / per group), collapsible groups, full-width sheet cards with icons. Chart opens from the hero chart button (tabs removed). Dark and light mode both supported. Not compiled here; build in Xcode.

Photo icons now have a crop screen and No background / Single color styles; sheet icons have a colour setting and a slightly larger glyph; dates in a sheet collapse. Files changed: Models, Store, Helpers, HomeView, SettingsView, SheetDetailView. Not compiled here; build in Xcode.

Entry editor layout: Fee, Load preset and the third-party Account picker now sit in a second row of the existing icon bar, in the same style and column width as Category, Place, Photo and Time (Fee opens a small sheet with the calculator keys; Account is a menu). Tags moved below the description box, so the description is reached with far less scrolling. Files changed: EntryEditor. Not compiled here; build in Xcode.
