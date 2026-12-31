# Inkfold

Inkfold is an iPad-first app for checking and annotating PDF notes with Apple Pencil. It opens PDFs in place from the Files app (this iPad, iCloud Drive, OneDrive, Google Drive), saves your markup back into the same file as standard PDF annotations, and adds writing space below a page or as new pages.

> **Status:** every change is built and tested on a GitHub Mac with an iPad simulator before it reaches `main`, and `main` is tested again after each merge (see `.github/workflows/ci.yml`). Nothing has run on a real iPad yet, so Apple Pencil feel, palm rejection, double-tap and squeeze, and saving back to OneDrive and Google Drive still need a check on a device.

## What it does

**Phase 1, reading and markup**

- **Library:** recent files, pinned files, "continue where you left off", search by file name, and an Open PDF button that uses the system Files picker. Each file shows where it came from and how far you've read.
- **Reader:** continuous vertical scroll, a strip of page thumbnails that shows your handwriting, zoom with two fingers in every tool or from the percentage in the top bar, search in the text, and go to page.
- **Markup:** a floating tool bar at the top of the page, away from the writing hand, with every button at least 44 points. Pen, highlighter, underline, eraser (whole strokes), lasso to move or recolour strokes, select text, and typed sticky notes. Tap the selected tool again for its colour and thickness (Fine, Medium, Bold), remembered between sessions. Undo and redo.
- **One-stroke text markup:** on pages with real text, a highlighter stroke across words becomes a PDF highlight ("Snap to text", on by default), and the underline tool turns one line under or through words into a PDF underline or strikethrough. On scans, strokes stay as drawn.
- **Apple Pencil:** the Pencil writes and a finger scrolls. The Pencil and touch settings (in the ⋯ menu) turn on drawing with a finger and set what double-tap and squeeze do: follow the system setting, switch to the eraser, switch back to the previous tool, or nothing. The first PDF you open shows a tip under the Pen button that says so and offers Draw with finger. It comes back once if three finger drags only scroll before anything is written.
- **Scanned PDFs:** Make text searchable reads the text on scanned pages on the iPad and adds an invisible text layer, so search and text selection work. Nothing leaves the device.
- **Writing space:** tap Add writing space, then the spot between two paragraphs, and five ruled lines open there. On a page set in columns they open in the tapped column only. The space opens around printed lines and pictures, so a full-width picture or chart moves down in one piece. To take lines out later, tap Add or remove writing space, tap the shaded lines, then Remove lines: what they pushed down moves back up with its highlights, notes and handwriting. If anything is written in the lines, Inkfold asks first, and Undo brings it all back. Inkfold keeps a record of added lines inside the PDF, so this works after closing and reopening. Lines added before it kept that record are recognised if they used Lined paper. Splitting a page in two is hidden until it has a line to drag and a preview.
- **Page tools (iPad):** insert a blank, lined, grid, dotted or Cornell page before or after, add space below or a notes page after, duplicate, rotate, delete, and drag to reorder.
- **Saving:** autosaves about 1.5 seconds after each change and when the app goes to the background, writing back to the original file through file coordination. iPadOS is asked for time to finish a save that is running as the app leaves the screen. A backup of the original is kept until the file closes after a good save. If a save fails, a banner offers "Try again" and "Export a copy", and the backup stays in the library. If the last save fails as you close, your version goes into Backups as "(my edits)", and if even that can't be written, the PDF stays open and asks what to do. If the list of backups can't be read, the backups still show, as "Unnamed PDF", until their names can be read again. Closing a window from the app switcher saves its PDF and lets another window open it. When a provider hands Inkfold a copy instead of the original, the reader says the notes are only on this iPad and offers Save back, then names where the file was saved. The top bar reads "Saved" with the place after it (OneDrive, iCloud Drive, Google Drive or This iPad) when the file's location makes that certain, and plain "Saved" when it doesn't. Its Library row reads "This iPad (copy)" until then. Inkfold moves such a copy out of the temporary folder into its own, so iPadOS can't clear it, and taking one off the list asks before deleting it.
- **Ads:** one banner along the bottom of the Library, and nowhere else, so nothing covers a page while you read or write. It waits for the second launch and for at least one file in the Library, keeps 66 points of room while loading so the list doesn't jump, and folds away if no ad comes. Ads are non-personalised. Where the law asks for consent, such as in the EU and UK, Google's consent form appears at the first Library visit that can show a banner, not on first launch, and **Ad privacy choices** in the Library options menu reopens it at any time. Builds use Google's test ads until the real AdMob IDs are set (see the release steps).
- **Library options:** Ad privacy choices where the law asks for it, Privacy policy, and Contact support. The last two show once their addresses are set (see the release steps).
- **iPhone:** reading and light markup. Page tools are iPad only for now.

**Phase 2, comfort**

- **Notes and highlights:** a list of every highlight, note and handwriting stroke by page, with a tap to jump there and a Markdown summary to share.
- **Tidy handwriting:** pick Tidy in the lasso and circle a line of writing. Its letters sit more evenly at the angle you wrote them, and drawings, arrows and underlines stay as they are. Turn on Tidy as I write in the pen's options and it happens by itself.
- **Write in a font:** turn it on in the pen's options and pick Playwrite New Zealand or Bad Script. The words you just wrote are read on the iPad and written again in that font, in the pen's colour, with a ballpoint look. One Undo brings your own writing back. Drawings, sums, single letters and anything Inkfold can't read with confidence stay as you wrote them. With Tidy as I write on too, those are tidied instead. The new letters are ordinary ink, so the eraser, lasso and saving work on them as usual.
- **Word by word:** with either of those on, the pen's options also let you choose when your writing changes: when you pause for a second, or word by word. Word by word, each word changes once you start the next one, and the last one when the pen rests. One Undo then brings back one word. Numbers and lone letters wait for the word after them, and a word you add to later, like a dot on an i, is read again as a whole. Tidying needs a few letters to see the angle, so the first short words on a line are tidied together with the next.
- **Flattened copy:** export a copy with the markup burned in, for people whose PDF reader hides annotations.
- **Saved templates:** save any page as a template and insert it later.
- **Side by side:** open two PDFs in two windows with Split View or Stage Manager.
- **Changed elsewhere:** if the file changes in OneDrive, Google Drive or another app while it's open, Inkfold stops saving and asks whether to save over it, keep both, or decide later.

**Phase 3, research**

- **Projects and codebook:** research projects with themes and subtopics.
- **Tagging:** highlight a passage and tap Add to a theme, select text and choose Highlight and tag, or tag a highlight from the Themes page.
- **Themes page:** opens from Themes in the Library's top bar and in an open PDF's (in the ⋯ menu where the window is narrow), and goes back to the same place. On a wide window it shows three columns: the themes with their colours and counts, the excerpts under the chosen theme from every PDF, and the tags of the picked excerpt. Portrait shows two columns and a narrow Split View shows one, with tagging in a sheet. Subtopic buttons narrow the list, and Open in PDF goes to the excerpt's page. Edits wait for Save tags, and leaving with unsaved ones asks first.
- **Untagged highlights:** every highlight over readable text in the Library's PDFs that has no theme in the open project. Inkfold reads the files that changed each time the page opens. It doesn't download files that aren't on the iPad. Those, and files that are gone, keep the highlights found earlier, and the page names them.
- **Export:** each theme's excerpts as a Word document or Markdown, with the source and page for each quote.

Not built yet: direct sign-in to OneDrive and Google Drive (the Files app already reaches both), and iCloud sync of the library and research projects. Both need accounts that only the owner can set up; see below.

## Open and run it on your Mac

You need a Mac with **Xcode 16 or later** (the project uses Xcode 16's folder-synced groups) and an iPad on **iPadOS 17 or later**.

1. Clone the repo and open `Inkfold.xcodeproj` in Xcode.
2. Wait for Xcode to resolve the local `InkfoldCore` package (it shows under Package Dependencies in the navigator).
3. Set your bundle identifier and Apple team in one step: run `scripts/set-app-id.sh com.yourname.inkfold ABCDE12345` from the repo folder (the team ID is on the Membership page at developer.apple.com). Every target reads both from `Config/Signing.xcconfig`, so there is nothing to change in Xcode's Signing & Capabilities beyond leaving **Automatically manage signing** ticked.
4. Pick an iPad simulator and press **Run** (⌘R).
5. To run on your iPad, connect it by cable, trust the Mac, turn on **Developer Mode** on the iPad (Settings > Privacy & Security), pick it as the run destination and press Run. The first time, approve the developer profile on the iPad under Settings > General > VPN & Device Management.
6. To run the unit tests, choose the **InkfoldCore** scheme and press ⌘U, or run `swift test` inside `Packages/InkfoldCore` in Terminal.

The simulator can't use an Apple Pencil, so test drawing there with "Draw with finger" switched on, and test the real Pencil behaviour on the iPad.

## Check these two things first

The plan calls these the two hard parts. If either fails, it changes the approach, so check them before anything else.

1. **Ink stays lined up while zooming and scrolling.** Open a long PDF on the iPad, write a few words with the Pencil on several pages, then pinch-zoom in and out, scroll away and back, and rotate the iPad. The ink should stay exactly on the words it was written over and stay sharp when zoomed in. Close and reopen the file and check the ink is still there and still erasable. Then open the same file in Preview or Acrobat and check the ink shows there too.
2. **Saving back to OneDrive and Google Drive.** With the OneDrive and Google Drive apps installed and signed in, open a PDF from each through Inkfold's Open PDF button, add a stroke, wait for "Saved" in the top bar, note whether it names the right place, close it, and check on the web (or another device) that the change reached the cloud copy. If one provider shows "Not saved" or the change never arrives, note which, because the plan's fallback is an explicit "Save back" step for that provider.

## How it fits together

```
Inkfold.xcodeproj
Config/Info.plist                 PDF document type and open-in-place
Inkfold/
  App/          app entry point
  Library/      recents, pinned, search, opening files and backups
  Document/     the opened file, the PDF engine interface and its PDFKit version, autosave
  Ink/          PencilKit canvases over each page, and stroke to PDF annotation conversion
  Reader/       reader screen, tool bar, search, go to page, sticky note editor
  Pages/        page tools and rendering of template and split pages
  Research/     research projects, tagging, the themes page and exports
  Support/      small bridges between the core package and UIKit
Packages/InkfoldCore/             platform-free maths with unit tests
  PageSpaceMapper                 PDF space to screen space for every page rotation
  SplitPlanner                    where each half goes when a page is split
  AddedSpace                      lines added inside a page, and how to take them out again
  PaperTemplate                   lined, grid, dotted and Cornell ruling
  WrittenWords                    where one word ends and the next begins
  WritingRun, PenInk              where new writing sits, and the pen look of font letters
  StrokeGeometry, ToolPalette, LibraryIndex
```

- **Ink storage:** every stroke is saved as a standard PDF ink annotation, so other PDF apps show it. Each annotation also carries its original PencilKit stroke under a private key, so Inkfold can reopen it as an editable stroke. If another app drops that key, Inkfold rebuilds the stroke from the annotation's path.
- **Pen fonts:** `Inkfold/PenFonts` holds a small copy of each font, its letters as single pen strokes, and its licence (both are under the SIL Open Font License). The font file picks and places the letters, joins included, and the strokes draw them. `scripts/make-pen-fonts.py` makes these files from any font whose licence allows it.
- **Pages with added lines:** the page is drawn again from the original in parts, with the lines between them. PDFKit still finds the text outside each part, so the page also carries a list of the words that really show, and search, highlights and the notes list go by it. The original is kept inside the PDF only when it has text and is under 750 KB. A bigger page isn't stored twice: taking its lines out rebuilds it from what it shows, so it looks the same.
- **Split:** the planner works in the page's displayed orientation, so a rotated page still splits top and bottom. Each new page is drawn from the original page as vector content, with ruling in the writing space, and annotations move with the half they sit on.
- **The PDF layer** sits behind the small `PDFEngine` protocol (`Document/PDFEngine.swift`), so a commercial SDK could replace PDFKit later without rewriting the screens.

## Release to the App Store

These steps need the app owner's Apple account, so they can't be done for you.

1. **Join the Apple Developer Program** at developer.apple.com (99 USD a year). Note your Team ID from the Membership page.
2. **Choose the bundle identifier,** such as `com.simplyautomate.inkfold`, and register it under Certificates, Identifiers & Profiles. Then run `scripts/set-app-id.sh com.simplyautomate.inkfold YOURTEAMID` and commit `Config/Signing.xcconfig`. That one file sets the identifier and team for the app and its tests.
3. **Set the real AdMob IDs:** in the AdMob console, add Inkfold as an iOS app and make one banner ad unit, then run `scripts/set-ad-ids.sh <app ID> <banner ad unit ID>` and commit `Config/Signing.xcconfig`. Until then debug builds show Google's test ads, which earn nothing, and Release builds (an archive or the TestFlight workflow) stop with an error so test ads can't reach the App Store. For an internal TestFlight build before the real IDs exist, tick **Allow Google's test ad IDs** when running the workflow, and never submit that build for review. In AdMob's Privacy & messaging page, publish a GDPR consent message so the consent form has something to show in the EU and UK.
4. **Set the privacy page and support email:** once the privacy policy is live, run `scripts/set-links.sh <privacy page> <support email>` and commit `Config/Signing.xcconfig`. The Library options menu opens both. Release builds stop while either is missing, because Apple asks for the policy inside the app. Internal TestFlight builds with **Allow Google's test ad IDs** ticked skip this check.
5. **Create the app in App Store Connect** (My Apps, then +), with the same bundle identifier, the name Inkfold and the primary category Productivity.
6. **Make an App Store Connect API key** (Users and Access, then Integrations, with the App Manager role) and download the `.p8` file.
7. **Add three repository secrets** in GitHub (Settings, then Secrets and variables, then Actions): `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY` (the whole text of the `.p8` file). The workflow takes the bundle identifier and team from `Config/Signing.xcconfig`; `APP_BUNDLE_ID` and `APPLE_TEAM_ID` secrets, if you add them, override it.
8. **Upload a build:** in GitHub, open Actions, pick **TestFlight**, press **Run workflow**, and give a build number one higher than the last. The workflow checks that it is a whole number above zero, runs the same tests as CI and uploads only if they pass. Google's ads SDK is pinned to version 13.13.0 (with its consent SDK pinned in `Package.resolved`), and CI and TestFlight both build with Xcode 16.4, so an update is always a deliberate change. The build appears in TestFlight in App Store Connect after Apple processes it.
9. **Test on your iPad** through the TestFlight app, using the two checks above.
10. **Fill in the store listing:** description, keywords, support URL, a privacy policy URL (the text is ready in `docs/privacy.md`; publish it somewhere public, such as GitHub Pages, and add a support email), iPad screenshots (13-inch) and, because the app also runs on iPhone, iPhone screenshots (6.9-inch). Because of the ads, the privacy answers are no longer "Data Not Collected": answer them from Google's guide to the App Store data disclosure for the Mobile Ads SDK, and keep "used for tracking" off, since ads are non-personalised and the app never asks for tracking permission. Inkfold itself still collects nothing.
11. **Submit for review.** Review usually takes one to three days, so allow a week before the launch date.

The app already declares that it uses no non-exempt encryption, so App Store Connect won't ask about export compliance for each build.
