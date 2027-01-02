import Foundation

/// Cuts a line's rect down to the letters, for an app whose text rects include the space between lines and
/// paragraphs (Pages, `PagesTextSurface` in the app target). The caret is as tall as the letters, so its rects at
/// a few places in the text give the top and bottom. Works with y up or down.
public enum CaretTrim {
    /// `line` from the top to the bottom of the `carets` standing in it, never bigger than `line`. Carets on
    /// another line are ignored; unchanged when none is left.
    public static func trim(_ line: CGRect, to carets: [CGRect]) -> CGRect {
        let own = carets.filter { $0.height > 0 && $0.midY > line.minY && $0.midY < line.maxY && $0.height < line.height + 4 }
        guard let bottom = own.map(\.minY).min(), let top = own.map(\.maxY).max() else { return line }
        let y0 = max(line.minY, bottom), y1 = min(line.maxY, top)
        guard y1 - y0 >= 4 else { return line }
        return CGRect(x: line.minX, y: y0, width: line.width, height: y1 - y0)
    }

    /// One character's rect as big as its whole field: the app's answer for text that isn't in this field.
    public static func fills(_ character: CGRect, _ field: CGRect) -> Bool {
        character.width > 100 && character.height > 50
            && character.width >= field.width * 0.95 && character.height >= field.height * 0.95
    }
}
