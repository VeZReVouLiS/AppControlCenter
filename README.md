# Rafi

Όλες σου οι εφαρμογές σε ένα πλέγμα, όπως ήταν το παλιό Launchpad, με φίλτρα,
συνδεδεμένους εξωτερικούς φακέλους/δίσκους και ενημερώσεις με ένα κλικ.

*All your Mac apps in one grid, like the old Launchpad, with filters, linked
external folders/drives and one-click updates.* — [English below](#english)

> Το «ράφι» όπου βρίσκονται όλες οι εφαρμογές σου. Ανεπίσημο, δεν σχετίζεται με την Apple.

---

## 🇬🇷 Τι κάνει

- **Όλες οι εφαρμογές**: δείχνει ό,τι υπάρχει στις `/Applications`, `/System/Applications`
  και `~/Applications` (και σε υποφακέλους, π.χ. Βοηθήματα).
- **Συνδεδεμένοι φάκελοι**: σύνδεσε όσους φακέλους ή εξωτερικούς δίσκους θέλεις. Οι εφαρμογές τους
  εμφανίζονται **στο τέλος** (ή ανακατεμένες αλφαβητικά, αν το αλλάξεις στις Ρυθμίσεις). Αν ο
  δίσκος δεν είναι συνδεδεμένος, το Rafi τον θυμάται και τον ξαναδείχνει μόλις τον συνδέσεις.
- **Φίλτρα**: Όλες · Προεγκατεστημένες · Εγκατεστημένες · Συνδεδεμένοι φάκελοι · Ενημερώσεις.
- **Ταξινόμηση**: Α–Ω, Ω–Α, Πρόσφατα προστεθειμένες. **Αναζήτηση** (Enter = άνοιγμα της πρώτης).
- **Ενημερώσεις χωρίς να ανοίξεις το App Store** (βλ. παρακάτω), με μπλε σήμα σε κάθε εφαρμογή,
  «Ενημέρωση όλων» και αριθμό στο εικονίδιο του Dock.
- **⌥⌘A** από οπουδήποτε για εμφάνιση/απόκρυψη (απενεργοποιείται στις Ρυθμίσεις).
- Ακολουθεί **τη γλώσσα** (Ελληνικά/Αγγλικά) και **το θέμα** (φωτεινό/σκούρο) του Mac.

### Από πού έρχονται οι ενημερώσεις

| Εφαρμογή από | Πώς βρίσκει την ενημέρωση | Πώς την εγκαθιστά |
|---|---|---|
| App Store (εφαρμογές Mac) | Δημόσιο iTunes Search API της Apple | Με το δωρεάν εργαλείο [`mas`](https://github.com/mas-cli/mas), χωρίς να ανοίξει το App Store (ζητά μία φορά κωδικό διαχειριστή) |
| App Store (εφαρμογές iPhone/iPad στον Mac) | Δημόσιο iTunes Search API της Apple | Ανοίγει η σελίδα Ενημερώσεων του App Store (το mas δεν τις υποστηρίζει) |
| Homebrew cask | `brew outdated --cask --greedy` | `brew upgrade --cask` |
| Ιστότοπο δημιουργού (Sparkle) | Το appcast του δημιουργού | Κατεβάζει, ελέγχει την υπογραφή EdDSA και την υπογραφή κώδικα (ίδιος δημιουργός) και αντικαθιστά την εφαρμογή |

Το `mas` εγκαθίσταται από τις Ρυθμίσεις του Rafi με ένα κλικ (χρειάζεται [Homebrew](https://brew.sh)).

### Εγκατάσταση από τον κώδικα

Χρειάζεσαι μόνο τα Command Line Tools (`xcode-select --install`), όχι Xcode.

```bash
./build.sh            # φτιάχνει το Build/Rafi.app
./build.sh --install  # και το αντιγράφει στις Εφαρμογές
```

Επειδή το build υπογράφεται ad-hoc (όχι με πληρωμένο Apple Developer ID), την πρώτη φορά
που θα το ανοίξεις από αρχείο που κατέβηκε από το internet: **Ρυθμίσεις συστήματος → Απόρρητο και
ασφάλεια → «Άνοιγμα ούτως ή άλλως»**.

### Απόρρητο

Το Rafi δεν συλλέγει τίποτα. Για τον έλεγχο ενημερώσεων στέλνει τα bundle identifiers των εφαρμογών
του App Store στο δημόσιο API της Apple και διαβάζει τα appcast των δημιουργών. Τίποτα άλλο δεν φεύγει
από τον υπολογιστή σου.

---

## English

**Rafi** brings back a dedicated "all apps" grid, now that macOS replaced Launchpad.

- Shows everything in `/Applications`, `/System/Applications` and `~/Applications` (including subfolders).
- **Linked folders**: add any folder or external drive; its apps appear **at the end** by default
  (or merged alphabetically). Disconnected drives are remembered and come back when plugged in.
- **Filters**: All · Built-in · Installed · Linked Folders · Updates. **Sort**: A–Z, Z–A, Recently Added.
- **Updates without opening the App Store**: Mac App Store apps via [`mas`](https://github.com/mas-cli/mas)
  (one admin password prompt; iPhone/iPad apps still open the App Store's Updates page, since mas can't update them),
  Homebrew casks via `brew`, and Sparkle apps directly, with EdDSA plus code-signature (same developer)
  verification before anything is replaced.
- Global shortcut **⌥⌘A**. Follows the system **language** (English/Greek) and **appearance** (light/dark).
- macOS 13 or later, Apple silicon and Intel.

### Build

```bash
./build.sh            # → Build/Rafi.app (Command Line Tools are enough, no Xcode needed)
./build.sh --install  # also copies it to /Applications
```

UI strings live in `Scripts/strings.py`; run it to regenerate `Resources/*.lproj/Localizable.strings`.
Developer aid: `Build/Rafi.app/Contents/MacOS/Rafi --snapshot out.png` renders the window offscreen
and prints the scan/update report.

### Privacy

No analytics. Update checks send App Store bundle identifiers to Apple's public iTunes Search API and
fetch developers' Sparkle appcasts.

### License

MIT. Not affiliated with Apple. "Launchpad", "App Store" and "macOS" are trademarks of Apple Inc.
