# Inkfold

Inkfold is an iPad-first app for checking and annotating PDF notes with Apple Pencil. It opens PDFs in place from the Files app (this iPad, iCloud Drive, OneDrive, Google Drive), saves your markup back into the same file as standard PDF annotations, and adds writing space by inserting or splitting pages.

> **Status: first draft, not yet built in Xcode.** The code was written on a machine without Xcode, so it has never been compiled or run. Expect a few compile errors to fix on the first build. The page maths in `Packages/InkfoldCore` has unit tests, but they haven't been run yet either.

## What's in phase 1

- **Library:** recent files, pinned files, "continue where you left off", search by file name, and an Open PDF button that uses the system Files picker. Each file shows where it came from and how far you've read.
- **Reader:** continuous vertical scroll, a page thumbnails rail, pinch zoom, search in the text, and go to page.
- **Markup:** pen, highlighter, eraser (whole strokes), lasso, highlight, underline and strikethrough on selected text, and typed sticky notes. Four quick colours and three thicknesses per tool, remembered between sessions. Undo and redo.
- **Apple Pencil:** the Pencil writes and a finger scrolls (a "Draw with finger" switch is in the ⋯ menu). Double-tap or squeeze follows your system Pencil setting and switches to the eraser or the previous tool.
- **Page tools (iPad):** insert a blank, lined, grid, dotted or Cornell page before or after, make writing space (split into two pages, extend the page down, or add a notes page after), duplicate, rotate, delete, and drag to reorder.
- **Saving:** autosaves about 1.5 seconds after each change and when the app goes to the background, writing back to the original file through file coordination. A backup of the original is kept until the file closes after a good save. If a save fails, a banner offers "Try again" and "Export a copy", and the backup stays in the library.
- **iPhone:** reading and light markup. Page tools are iPad only for now.

Not in this draft yet: lasso recolour, palm rejection settings beyond the finger switch, OCR for scanned PDFs, and anything from phases 2 and 3 of the plan (direct OneDrive and Google Drive sign-in, annotation summaries, research tagging).

## Open and run it on your Mac

You need a Mac with **Xcode 16 or later** (the project uses Xcode 16's folder-synced groups) and an iPad on **iPadOS 17 or later**.

1. Clone the repo and open `Inkfold.xcodeproj` in Xcode.
2. Wait for Xcode to resolve the local `InkfoldCore` package (it shows under Package Dependencies in the navigator).
3. Select the **Inkfold** target, open **Signing & Capabilities**, tick **Automatically manage signing**, and pick your Apple ID team. Change the bundle identifier from the placeholder `com.example.inkfold` to something of your own, such as `com.yourname.inkfold`.
4. Pick an iPad simulator and press **Run** (⌘R) to check that it builds. Fix any compile errors Xcode shows; they should be small.
5. To run on your iPad, connect it by cable, trust the Mac, turn on **Developer Mode** on the iPad (Settings > Privacy & Security), pick it as the run destination and press Run. The first time, approve the developer profile on the iPad under Settings > General > VPN & Device Management.
6. To run the unit tests, choose the **InkfoldCore** scheme and press ⌘U, or run `swift test` inside `Packages/InkfoldCore` in Terminal.

The simulator can't use an Apple Pencil, so test drawing there with "Draw with finger" switched on, and test the real Pencil behaviour on the iPad.

## Check these two things first

The plan calls these the two hard parts. If either fails, it changes the approach, so check them before anything else.

1. **Ink stays lined up while zooming and scrolling.** Open a long PDF on the iPad, write a few words with the Pencil on several pages, then pinch-zoom in and out, scroll away and back, and rotate the iPad. The ink should stay exactly on the words it was written over and stay sharp when zoomed in. Close and reopen the file and check the ink is still there and still erasable. Then open the same file in Preview or Acrobat and check the ink shows there too.
2. **Saving back to OneDrive and Google Drive.** With the OneDrive and Google Drive apps installed and signed in, open a PDF from each through Inkfold's Open PDF button, add a stroke, wait for "Saved" in the top bar, close it, and check on the web (or another device) that the change reached the cloud copy. If one provider shows "Not saved" or the change never arrives, note which, because the plan's fallback is an explicit "Save back" step for that provider.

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
  Support/      small bridges between the core package and UIKit
Packages/InkfoldCore/             platform-free maths with unit tests
  PageSpaceMapper                 PDF space to screen space for every page rotation
  SplitPlanner                    where each half goes when a page is split
  PaperTemplate                   lined, grid, dotted and Cornell ruling
  StrokeGeometry, ToolPalette, LibraryIndex
```

- **Ink storage:** every stroke is saved as a standard PDF ink annotation, so other PDF apps show it. Each annotation also carries its original PencilKit stroke under a private key, so Inkfold can reopen it as an editable stroke. If another app drops that key, Inkfold rebuilds the stroke from the annotation's path.
- **Split:** the planner works in the page's displayed orientation, so a rotated page still splits top and bottom. Each new page is drawn from the original page as vector content, with ruling in the writing space, and annotations move with the half they sit on.
- **The PDF layer** sits behind the small `PDFEngine` protocol (`Document/PDFEngine.swift`), so a commercial SDK could replace PDFKit later without rewriting the screens.
