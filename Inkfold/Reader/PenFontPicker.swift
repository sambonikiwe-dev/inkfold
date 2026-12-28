import InkfoldCore
import PencilKit
import SwiftUI

/// The pen's font switch and, once it is on, the fonts drawn with the pen's own
/// colour so the choice shows how the writing will look.
struct PenFontPicker: View {
    @ObservedObject var session: DocumentSession

    var body: some View {
        Toggle("Write in a font", isOn: $session.writesInPenFont)
        if session.writesInPenFont {
            VStack(spacing: 4) {
                ForEach(PenFont.allCases) { font in
                    row(for: font)
                }
            }
        }
        Text("Words Inkfold can read are rewritten in the font. Undo brings your writing back.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func row(for font: PenFont) -> some View {
        let isChosen = session.penFont == font
        let colour = session.palette.colour(for: .pen).uiColor
        return Button {
            session.penFont = font
        } label: {
            HStack {
                if let sample = PenFontSample.image(of: font, colour: colour) {
                    Image(uiImage: sample)
                } else {
                    Text(font.title)
                }
                Spacer()
                if isChosen {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: MarkupToolbar.minimumTarget)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isChosen ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isChosen ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(font.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// When handwriting changes, for both the font and tidying.
struct WritingChangePicker: View {
    @ObservedObject var session: DocumentSession

    var body: some View {
        Picker("Change my writing", selection: $session.changesWordByWord) {
            Text("When I pause").tag(false)
            Text("Word by word").tag(true)
        }
        .pickerStyle(.segmented)
        Text(session.changesWordByWord
            ? "Each word changes once you start the next one. The last one changes when the pen rests."
            : "Everything you just wrote changes when the pen rests for a second.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// A few words in a pen font, drawn the way the pen writes them.
enum PenFontSample {
    static func image(of font: PenFont, colour: UIColor) -> UIImage? {
        guard let book = PenFontBook.book(for: font), let words = book.words(in: "Notes in this font") else { return nil }
        let paths = WritingRun.sample(of: words, xHeight: book.xHeight, letterHeight: 11)
        let drawing = PKDrawing(strokes: PenFontWriter.strokes(along: paths, colour: colour, width: 1.4))
        guard !drawing.bounds.isEmpty else { return nil }
        var image: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: drawing.bounds.insetBy(dx: -2, dy: -2), scale: 2)
        }
        return image
    }
}
