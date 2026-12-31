# App Control Center

Όλες οι εφαρμογές του Mac σου σε ένα πλέγμα, όπως ήταν το παλιό Launchpad, με φίλτρα,
συνδεδεμένους εξωτερικούς φακέλους/δίσκους και ενημερώσεις με ένα κλικ.

*All your Mac apps in one grid, like the old Launchpad, with filters, linked external
folders/drives and one-click updates.*

📖 **Οδηγός εγκατάστασης και χρήσης:** [Ελληνικά](docs/GUIDE.el.md) · **Install & user guide:** [English](docs/GUIDE.en.md)

> Ανεπίσημο εργαλείο, δεν σχετίζεται με την Apple. · Unofficial, not affiliated with Apple.

---

## 🇬🇷 Με μια ματιά

![Το κύριο παράθυρο του App Control Center με τις εφαρμογές του macOS](docs/images/main-el.png)

- **Όλες οι εφαρμογές**: όσα υπάρχουν στις `/Applications`, `/System/Applications` και `~/Applications`,
  μαζί με τους υποφακέλους (π.χ. Βοηθήματα).
- **Συνδεδεμένοι φάκελοι**: πρόσθεσε φακέλους ή εξωτερικούς δίσκους με εφαρμογές. Εμφανίζονται
  **στο τέλος**, και όσοι δίσκοι δεν είναι συνδεδεμένοι επανέρχονται μόλις τους συνδέσεις.
- **Φίλτρα**: Όλες · Προεγκατεστημένες · Εγκατεστημένες · Συνδεδεμένοι φάκελοι · Ενημερώσεις.
- **Ταξινόμηση** Α–Ω / Ω–Α / Πρόσφατα προστεθειμένες, και **αναζήτηση**.
- **Ενημερώσεις χωρίς να ανοίξεις το App Store**, και για εφαρμογές από Homebrew ή από ιστότοπους δημιουργών.
- **⌥⌘A** από οπουδήποτε. Ακολουθεί τη **γλώσσα** (Ελληνικά/Αγγλικά) και το **θέμα** του Mac.
- macOS 13 ή νεότερο, Apple silicon και Intel.

**Γρήγορη εγκατάσταση:** κατέβασε το `AppControlCenter-x.y.z.zip` από τα
[Releases](../../releases/latest), σύρε την εφαρμογή στις Εφαρμογές και ακολούθησε το
[βήμα του πρώτου ανοίγματος](docs/GUIDE.el.md#2-πρώτο-άνοιγμα).

## 🇬🇧 At a glance

![The App Control Center main window showing the macOS apps](docs/images/main-en.png)

- **Every app**: everything in `/Applications`, `/System/Applications` and `~/Applications`, subfolders included.
- **Linked folders**: add folders or external drives with apps. They appear **at the end**, and
  disconnected drives come back as soon as you plug them in.
- **Filters**: All · Built-in · Installed · Linked Folders · Updates.
- **Sort** A–Z / Z–A / Recently Added, plus **search**.
- **Updates without opening the App Store**, plus Homebrew apps and apps from developer websites.
- **⌥⌘A** from anywhere. Follows the Mac's **language** (English/Greek) and **appearance**.
- macOS 13 or later, Apple silicon and Intel.

**Quick install:** download `AppControlCenter-x.y.z.zip` from [Releases](../../releases/latest),
drag the app to Applications, then follow the [first-launch step](docs/GUIDE.en.md#2-first-launch).

---

## Για προγραμματιστές · For developers

```bash
./build.sh            # → "Build/App Control Center.app" (Command Line Tools are enough, no Xcode)
./build.sh --install  # also installs it to /Applications and opens it
./build.sh --zip      # also makes dist/AppControlCenter-<version>.zip for a GitHub release
```

- Swift Package, SwiftUI + AppKit, no third-party dependencies.
- UI strings live in `Scripts/strings.py`. Run it to regenerate `Resources/*.lproj/Localizable.strings`.
- Developer aid: `"Build/App Control Center.app/Contents/MacOS/AppControlCenter" --snapshot out.png`
  renders the window offscreen and prints the scan and update report.
- Developer aid: `ACC_SCAN_ROOTS=/System/Applications` limits the scan to those folders (used for the screenshots).
- Update log: `~/Library/Logs/AppControlCenter.log`.

## Απόρρητο · Privacy

Δεν συλλέγει τίποτα. Για τον έλεγχο ενημερώσεων στέλνει τα bundle identifiers των εφαρμογών του App Store
στο δημόσιο iTunes Search API της Apple και διαβάζει τα appcast των δημιουργών.

No analytics. Update checks send App Store bundle identifiers to Apple's public iTunes Search API and
fetch developers' Sparkle appcasts. Nothing else leaves your Mac.

## Άδεια · License

MIT, see [LICENSE](LICENSE). "Launchpad", "App Store" and "macOS" are trademarks of Apple Inc.
